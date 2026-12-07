#!/usr/bin/env bash
# Print a stable description of this session's VM: OS, packages, Nix profiles, the fleetrc role,
# PATH as Claude's tools see it, toolchains, global packages, workspace checkouts and ~/.claude.
# Two sessions started from the same environment should print the same manifest; `diff` shows drift.
# Never prints a variable's value, except PATH. Session-specific names and values are left out.
set -uo pipefail
workspace=${FLEETRC_WORKSPACE:-/home/user}
sec() { printf '\n## %s\n' "$1"; }
ver() { command -v "$1" >/dev/null 2>&1 && printf '%s: %s\n' "$1" "$("$@" 2>&1 | grep -v '^Picked up' | head -1)" || printf '%s: (none)\n' "$1"; }

sec system
sed -n 's/^PRETTY_NAME=//p' /etc/os-release | tr -d '"'
echo "kernel: $(uname -r) $(uname -m)"
echo "cpus: $(nproc)"
echo "mem_gb: $(awk '/MemTotal/ {printf "%d", $2/1048576 + 0.5}' /proc/meminfo)"
echo "disk_root_gb: $(df -BG --output=size / | tail -1 | tr -dc 0-9)"
echo "user: $(id -un) home: $HOME shell: ${SHELL:-}"

sec "fleetrc role"
if [ -d /etc/fleetrc ]; then
  echo "role: $(cat /etc/fleetrc/role 2>/dev/null)"
  jq -c '{toolsets, tools, secrets, needs_hosts}' /etc/fleetrc/spec.json 2>/dev/null
else echo "(no role applied)"; fi
echo "bashrc hook: $(grep -c 'profile.d/fleetrc.sh' /etc/bash.bashrc 2>/dev/null)"
echo "profile: $(readlink -f /nix/var/nix/profiles/fleetrc 2>/dev/null || echo none)"

sec "nix"
ver nix --version
for p in /nix/var/nix/profiles/default /nix/var/nix/profiles/fleetrc; do
  [ -e "$p" ] && { echo "# $p -> $(readlink -f "$p" | cut -c1-44)"; ls "$p/bin" 2>/dev/null | sort | tr '\n' ' '; echo; }
done

sec "PATH (Claude's Bash tool: non-login)"
echo "$PATH" | tr : '\n' | grep -v '/rm-guard/'
sec "PATH (login shell)"
bash -lc 'echo "$PATH"' 2>/dev/null | tr : '\n' | grep -v '/rm-guard/'

sec "role tools reachable"
if [ -f /etc/fleetrc/spec.json ]; then
  for t in $(jq -r '.provides[]' /etc/fleetrc/spec.json); do
    a=$(command -v "$t" >/dev/null && echo yes || echo NO)
    b=$(bash -lc "command -v $t" >/dev/null 2>&1 && echo yes || echo NO)
    echo "$t: tool-shell=$a login=$b"
  done
fi

sec toolchains
for t in node npm python3 pip3 rustc cargo ruby bun deno uv gh docker git jq rg; do ver "$t" --version; done
ver go version
ver java -version

sec "global packages"
echo "# npm -g"; npm ls -g --depth 0 --parseable 2>/dev/null | sed 1d | xargs -rn1 basename | sort
echo "# pip (system)"; pip3 list --format=freeze 2>/dev/null | sort
echo "# cargo install"; cargo install --list 2>/dev/null | grep -v '^ '

sec "apt packages"
dpkg-query -W -f '${Package}=${Version}\n' 2>/dev/null | sort

sec "env var names"
env -0 | tr '\0' '\n' | grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' | tr -d = | grep -vE '^(CLAUDE_CODE_SESSION_ID|CLAUDE_CODE_.*_ID|SHLVL|_|OLDPWD|PWD|HOSTNAME)$' | sort -u

sec "workspace checkouts"
for r in "$workspace"/*/ "$workspace"/*/*/; do
  [ -d "$r/.git" ] || continue
  r=${r%/}
  echo "${r#"$workspace"/}: $(git -C "$r" rev-parse --short HEAD 2>/dev/null) dirty=$(git -C "$r" status --porcelain 2>/dev/null | wc -l)"
done

sec "~/.claude (no transcripts)"
[ -d "$HOME/.claude" ] && (cd "$HOME/.claude" && find . -type f ! -name '*.jsonl' ! -path './rm-guard/*' ! -path './shell-snapshots/*' ! -path './todos/*' ! -path './statsig/*' ! -path './session-env/*' ! -path './debug/*' ! -path './file-history/*' -printf '%P\n' | sort)
