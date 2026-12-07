# shellcheck shell=bash
# fleetrc: apply a role to this box, report what it has, or carry its live state across sessions.
#   fleetrc apply <role> [--path P]  build role.<role> from $FLEETRC_SRC (default: cwd), or take the
#                                 already-downloaded store path P, and install it
#   fleetrc status                show the applied role, its tools and which of its secrets are set
#   fleetrc snapshot [<store>] [--env NAME] [--transcripts] [--commit]
#                                 copy this session's live state into <store>/snapshots/<env>/<time>/
#                                 (store default: $FLEETRC_STATE, else $FLEETRC_WORKSPACE/fleetrc-sync-store)
#   fleetrc restore <snapshot>    put a snapshot's work back into this session's checkouts
profile=/nix/var/nix/profiles/fleetrc
state=/etc/fleetrc
src=${FLEETRC_SRC:-$PWD}

die() { echo "fleetrc: $*" >&2; exit 1; }

apply() {
  local role=${1:?usage: fleetrc apply <role> [--path <store path>]} out
  if [ "${2:-}" = --path ]; then
    # a role already in the store (downloaded from the cache): nothing to build or evaluate
    out=${3:?--path needs a store path}
  else
    [ -f "$src/default.nix" ] || die "no fleetrc checkout at $src (set FLEETRC_SRC)"
    out=$(nix-build --no-out-link "$src" -A "role.$role") || die "unknown or broken role: $role"
  fi
  [ -f "$out/fleetrc-spec.json" ] || die "$out is not a fleetrc role (no fleetrc-spec.json)"
  nix-env -p "$profile" --set "$out" >/dev/null
  mkdir -p "$state" /etc/profile.d
  echo "$role" > "$state/role"
  cp "$out/fleetrc-spec.json" "$state/spec.json"
  # shellcheck disable=SC2016 # $PATH must expand at login, not now
  printf 'export PATH=%s/bin:$PATH\n' "$profile" > /etc/profile.d/fleetrc.sh
  # Claude's shell snapshot comes from /etc/bash.bashrc. Hook in at the top, like the Nix installer,
  # so non-interactive shells (which return early further down) get the profile too.
  if ! grep -qs 'profile.d/fleetrc.sh' /etc/bash.bashrc; then
    { echo '[ -e /etc/profile.d/fleetrc.sh ] && . /etc/profile.d/fleetrc.sh # fleetrc'
      cat /etc/bash.bashrc 2>/dev/null; } > /etc/bash.bashrc.fleetrc
    mv /etc/bash.bashrc.fleetrc /etc/bash.bashrc
  fi
  echo "fleetrc: role $role applied ($out)"
}

status() {
  [ -f "$state/role" ] || die "no role applied"
  echo "role: $(cat "$state/role")"
  echo "tools: $(jq -r '.tools | join(" ")' "$state/spec.json")"
  local s
  for s in $(jq -r '.secrets[]' "$state/spec.json"); do
    if [ -n "${!s:-}" ]; then echo "secret $s: set"; else echo "secret $s: MISSING"; fi
  done
}

# --- live state -------------------------------------------------------------------------------
# A snapshot is plain files, meant to be committed to a state repo:
#   meta.json                     when, which session, environment, role, fleetrc revision
#   status.txt                    `fleetrc status` (secret NAMES with set/MISSING, never values)
#   tools.txt                     what the Nix profiles hold, plus base toolchain versions
#   repos/<name>/state.json       remote, branch, HEAD, upstream of each checkout in the workspace
#   repos/<name>/unpushed.bundle  commits on no remote branch (git bundle; `git fetch` it back)
#   repos/<name>/changes.patch    uncommitted changes to tracked files (binary-safe)
#   repos/<name>/untracked/       untracked, not-ignored files up to $FLEETRC_MAX_FILE bytes each
#   claude/                       ~/.claude memory and settings; session transcripts with --transcripts
# Before anything is kept, every file is scanned for the values of this session's secret-looking
# environment variables. One hit deletes the snapshot and fails, naming the variable, not the value.
workspace=${FLEETRC_WORKSPACE:-/home/user}
# The state repo was called mirrord-environments before it was renamed; accept either checkout.
default_store=${FLEETRC_STATE:-$workspace/fleetrc-sync-store}
if [ -z "${FLEETRC_STATE:-}" ] && [ ! -d "$default_store/.git" ] && [ -d "$workspace/mirrord-environments/.git" ]; then
  default_store=$workspace/mirrord-environments
fi
max_file=${FLEETRC_MAX_FILE:-5000000}

# Text views of everything in a snapshot for the secret scan. A bundle holds only the unpushed
# commits and needs the repo's history to open, so its commits are read from the source checkout.
snapshot_text() {
  local dir=$1 b repo
  grep -rIl --exclude='*.bundle' '' "$dir" | while read -r f; do cat "$f"; done
  for b in "$dir"/repos/*/unpushed.bundle; do
    [ -f "$b" ] || continue
    repo=$(jq -r .path "$(dirname "$b")/state.json")
    git -C "$repo" log -p HEAD --not --remotes || echo "fleetrc: cannot read unpushed commits of $repo"
  done
}

secret_scan() {
  local dir=$1 kv name value hits=0 checked=0 text
  text=$(mktemp)
  snapshot_text "$dir" > "$text"
  if grep -q '^fleetrc: cannot read unpushed commits' "$text"; then
    echo "fleetrc: could not scan every unpushed commit" >&2
    hits=1
  fi
  while IFS= read -r -d '' kv; do
    name=${kv%%=*}
    value=${kv#*=}
    [[ $name =~ TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL|API_KEY|ACCESS_KEY|PRIVATE_KEY|AUTH ]] || continue
    [ ${#value} -ge 12 ] || continue
    checked=$((checked + 1))
    if grep -qF -- "$value" "$text"; then
      echo "fleetrc: the value of \$$name appears in the snapshot" >&2
      hits=1
    fi
  done < <(env -0)
  rm -f "$text"
  echo "fleetrc: secret scan checked $checked secret-looking variables" >&2
  return $hits
}

snapshot_repo() {
  local repo=$1 out=$2 remote
  mkdir -p "$out"
  # strip any credentials from the remote URL
  remote=$(git -C "$repo" remote get-url origin 2>/dev/null | sed -E 's#://[^/@]*@#://#' || true)
  jq -n \
    --arg path "$repo" --arg remote "$remote" \
    --arg branch "$(git -C "$repo" branch --show-current)" \
    --arg head "$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)" \
    --arg upstream "$(git -C "$repo" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null || true)" \
    '{path: $path, remote: $remote, branch: $branch, head: $head, upstream: $upstream}' > "$out/state.json"
  if [ -n "$(git -C "$repo" rev-list HEAD --not --remotes 2>/dev/null | head -1)" ]; then
    git -C "$repo" bundle create -q "$out/unpushed.bundle" HEAD --not --remotes
  fi
  git -C "$repo" diff HEAD --binary > "$out/changes.patch" 2>/dev/null || true
  [ -s "$out/changes.patch" ] || rm -f "$out/changes.patch"
  git -C "$repo" ls-files --others --exclude-standard -z | while IFS= read -r -d '' f; do
    if [ "$(stat -c %s "$repo/$f")" -le "$max_file" ]; then
      mkdir -p "$out/untracked/$(dirname "$f")"
      cp -p "$repo/$f" "$out/untracked/$f"
    else
      echo "$f" >> "$out/untracked-too-large.txt"
    fi
  done
}

snapshot() {
  local store="" env="" transcripts=0 commit=0 dir stamp repo name f
  while [ $# -gt 0 ]; do
    case "$1" in
      --env) env=$2; shift ;;
      --transcripts) transcripts=1 ;;
      --commit) commit=1 ;;
      -*) die "unknown option $1" ;;
      *) store=$1 ;;
    esac
    shift
  done
  [ -n "$store" ] || store=$default_store
  [ -d "$store/.git" ] || die "no state repo at $store (attach indeterminate-systems/fleetrc-sync-store, or pass <store>)"
  store=$(realpath "$store")
  [ -n "$env" ] || env=$(cat "$state/role" 2>/dev/null || echo unmanaged)
  env=$(echo "$env" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-|-$//g')
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  dir=$store/snapshots/$env/$stamp-${CLAUDE_CODE_SESSION_ID:0:8}
  mkdir -p "$dir"

  jq -n --arg at "$stamp" --arg env "$env" \
    --arg session "${CLAUDE_CODE_SESSION_ID:-}" \
    --arg role "$(cat "$state/role" 2>/dev/null || true)" \
    --arg fleetrc "$(git -C "$src" rev-parse HEAD 2>/dev/null || true)" \
    --arg claude_code "${CLAUDE_CODE_VERSION:-}" \
    --arg os "$(sed -n 's/^PRETTY_NAME="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release 2>/dev/null)" \
    '{captured_at: $at, environment: $env, session_id: $session, role: $role,
      fleetrc_rev: $fleetrc, claude_code: $claude_code, os: $os}' > "$dir/meta.json"
  status > "$dir/status.txt" 2>&1 || true
  {
    echo "# /nix/var/nix/profiles/fleetrc"; nix-env -q -p "$profile" 2>/dev/null || true
    echo "# default Nix profile"; nix profile list 2>/dev/null | grep -E '^(Name|Store paths)' || true
    echo "# toolchains"
    for t in node python3 go rustc java ruby bun uv gh docker nix; do
      command -v "$t" >/dev/null && printf '%s: %s\n' "$t" "$("$t" --version 2>&1 | head -1)"
    done
  } > "$dir/tools.txt"

  for repo in "$workspace"/*/ "$workspace"/*/*/; do
    [ -d "$repo/.git" ] || continue
    repo=${repo%/}
    [ "$(realpath "$repo")" = "$store" ] && continue   # the state repo itself is not work to save
    name=${repo#"$workspace"/}
    snapshot_repo "$repo" "$dir/repos/${name//\//__}"
  done

  mkdir -p "$dir/claude"
  for f in "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md"; do
    [ -f "$f" ] && cp -p "$f" "$dir/claude/"
  done
  for f in "$HOME"/.claude/projects/*/memory; do
    [ -d "$f" ] || continue
    mkdir -p "$dir/claude/projects/$(basename "$(dirname "$f")")"
    cp -rp "$f" "$dir/claude/projects/$(basename "$(dirname "$f")")/"
  done
  if [ "$transcripts" = 1 ]; then
    for f in "$HOME"/.claude/projects/*/*.jsonl; do
      [ -f "$f" ] || continue
      mkdir -p "$dir/claude/projects/$(basename "$(dirname "$f")")"
      cp -p "$f" "$dir/claude/projects/$(basename "$(dirname "$f")")/"
    done
  fi

  if ! secret_scan "$dir"; then
    rm -rf "$dir"
    rmdir "$(dirname "$dir")" 2>/dev/null || true
    die "snapshot discarded: it contained secret values (see above)"
  fi
  echo "fleetrc: snapshot written to $dir"
  if [ "$commit" = 1 ]; then
    git -C "$store" add "$dir"
    git -C "$store" commit -q -m "snapshot: $env $stamp" -- "$dir"
    echo "fleetrc: committed in $store (push it to keep it)"
  fi
}

restore() {
  local snap=${1:?usage: fleetrc restore <snapshot-dir>} r name target branch remote
  [ -f "$snap/meta.json" ] || die "$snap is not a snapshot (no meta.json)"
  for r in "$snap"/repos/*/; do
    [ -f "$r/state.json" ] || continue
    name=$(basename "$r"); name=${name//__//}
    target=$workspace/$name
    if [ ! -d "$target/.git" ]; then
      remote=$(jq -r .remote "$r/state.json")
      if [ -z "$remote" ] || ! git clone -q "$remote" "$target" 2>/dev/null; then
        echo "fleetrc: skip $name: no checkout at $target and cloning failed"
        continue
      fi
    fi
    if [ -f "$r/unpushed.bundle" ]; then
      git -C "$target" fetch -q "$r/unpushed.bundle" "HEAD:refs/fleetrc/restored"
      if git -C "$target" merge-base --is-ancestor HEAD refs/fleetrc/restored; then
        git -C "$target" merge -q --ff-only refs/fleetrc/restored
        echo "fleetrc: $name: fast-forwarded to the snapshot's unpushed commits"
      else
        branch=fleetrc-restored-$(jq -r .captured_at "$snap/meta.json")
        git -C "$target" branch -f "$branch" refs/fleetrc/restored
        echo "fleetrc: $name: HEAD has moved on; the snapshot's commits are on branch $branch"
      fi
    fi
    if [ -f "$r/changes.patch" ]; then
      if git -C "$target" apply --3way "$(realpath "$r/changes.patch")" 2>/dev/null; then
        echo "fleetrc: $name: uncommitted changes re-applied"
      else
        echo "fleetrc: $name: changes.patch did not apply cleanly; apply it by hand: $r/changes.patch"
      fi
    fi
    if [ -d "$r/untracked" ]; then
      cp -rn "$r/untracked/." "$target/"
      echo "fleetrc: $name: untracked files restored (existing files kept)"
    fi
  done
  if [ -d "$snap/claude/projects" ]; then
    mkdir -p "$HOME/.claude/projects"
    cp -rn "$snap/claude/projects/." "$HOME/.claude/projects/"
    echo "fleetrc: Claude memory restored into ~/.claude/projects (existing files kept)"
  fi
}

case "${1:-}" in
  apply) [ $# -eq 2 ] || { [ $# -eq 4 ] && [ "$3" = --path ]; } || die "usage: fleetrc apply <role> [--path <store path>]"
    shift; apply "$@" ;;
  status) status ;;
  snapshot) shift; snapshot "$@" ;;
  restore) [ $# -eq 2 ] || die "usage: fleetrc restore <snapshot-dir>"; restore "$2" ;;
  *) die "usage: fleetrc apply <role> [--path <store path>] | status | snapshot <store> [...] | restore <snapshot-dir>" ;;
esac
