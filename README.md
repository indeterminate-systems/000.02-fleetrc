# fleetrc

All Claude cloud environments, managed as one checked fleet. Each environment gets a **role**. Its setup
script is a small generated bootstrap that builds that role from this repo.

| Term | Meaning |
|---|---|
| Environment | the saved claude.ai config (network, env var names, setup script). Deploying here needs the user's approval. |
| Role | what fleetrc defines: tools, the secrets it may receive, the hosts it needs. One role can serve several environments. |
| Session | a temporary container started from an environment. It re-applies the role every time it starts. |

## Layout

```
fleet/schema.ncl         Nickel contracts: Toolset, Role, Environment
fleet/toolsets.ncl       toolsets: base, pins, nix, fly (packages, provided binaries, secrets, hosts)
fleet/roles.ncl          roles as lists of toolsets: base, nix
fleet/inventory.json     what claude.ai has: ids, network, variable names (written by fleet sync)
fleet/environments.ncl   what we intend per environment: role, managed, notes (1 managed, 4 inventory-only)
fleet/main.ncl           checks role references, generates every file below
generated/fleet.json     data that Nix and Yen read
generated/setup/*.sh     setup script for each managed environment
.github/workflows/       CI (generated too): fleetrc.yml checks, build.yml builds and publishes roles
roles/default.nix        Nix-only extras per role (NixOS module, Home Manager module, Hjem files)
default.nix              flake-less entry: rc, role.<name>, roles.<name>.*, check, tests, shell
bin/rc                   run a role in a session in one of five modes (below)
nix/fleetrc.sh           the `fleetrc apply|status|snapshot|restore` command
templates/               .claude settings and CLAUDE.md starting points for sessions
.claude/commands/        /fleet-sync: refresh fleet/inventory.json from the live settings
nix/yen/                 Yen model (built from fleet.json), rules, rule tests
npins/                   nixpkgs (channel pin); yen, hjem, home-manager, kiri (git pins)
```

## Workflow

```bash
nix-shell -A shell                  # nickel, npins, jq, nixfmt, shellcheck
$EDITOR fleet/roles.ncl
./generate                          # nickel export → generated/, CI
nix-build -A check -A tests         # Yen rules hold; each rule fires on its mistake
nix-build -A role.nix               # build a role
npins update                        # move every pin to its latest revision
```

`./generate --check` fails when a committed generated file has drifted from `fleet/*.ncl`. CI runs it.

## Use a role in a session

    /opt/fleetrc/bin/rc <role> [mode]

| mode | what you get | systemd services | time in a fresh session* |
|---|---|---|---|
| `profile` (default) | role packages on PATH via the default Nix profile | no | ~3 s |
| `hjem` | [Hjem](https://hjem.feel-co.org/) standalone: packages + managed files, generations | no | seconds |
| `home` | Home Manager generation (build only; run its `activate`) | no | seconds |
| `nspawn` | the role's NixOS booted with systemd-nspawn, no Docker | yes | ~17 s |
| `docker` | the role's NixOS from its OCI image (pulled from ghcr.io, else built) | yes | ~60 s built locally |

\* Measured 2026-11-19 with a warm local store. Without the cache, the first build adds download time.

**Cache:** CI (`build.yml`) builds every role and pushes it to the public Cachix cache
[`fleetrc`](https://fleetrc.cachix.org) (needs the `CACHIX_AUTH_TOKEN` secret). On main it also pins each
role as `role-<name>`. A setup script downloads that pin by store path and runs
`fleetrc apply <role> --path <path>`, so a session needs no fleetrc checkout and never evaluates Nix
(cloud sessions can't download GitHub tarballs, which flake inputs and many pins need). Only if the pin
is missing does it build from a checkout. `rc` uses the same cache (`$FLEETRC_CACHE`, default `fleetrc`).
OCI images go to `ghcr.io/<owner>/fleetrc-<role>`.

**Pins:** [npins](npins/sources.json). nixpkgs is a channel pin. Git pins are fetched with git
(`--submodules` or `--forge none`), because cloud sessions block GitHub tarball downloads.

## Yen rules (`nix/yen/rules.nix`)

Derived relations `role-secret` and `role-needs`: a role uses a secret or needs a host when one of its toolsets does.

- **secret-not-in-role**: an environment holds a secret only if a toolset of its role uses it.
- **role-secret-missing**: every secret the role's toolsets use is saved on the environment.
- **network-misses-role-host**: on a `limited` network, every host the role needs is allowed.

Inventory-only environments (`managed = false`) aren't checked until they get a role. `role.<name>`
also fails to build if a binary one of its toolsets `provides` is missing.

The toolset layer follows vix's `yen-modules` (pin `vix`, branch `yen`). It adopts their patterns, not
their code, because those modules need flake inputs and home-manager or NixOS:
`envs/langs.nix` (environments from ref-typed toolsets), `topology/secrets.nix` and `secrets-need-trusted`
(a secret only reaches a place that uses it), `yen.relations` (rules over derived relations), and
`checks/infra.nix` (model facts checked against the build).

## Fleet sync

Two directions, because a sandbox has two kinds of state.

**Settings (claude.ai → repo).** Run `/fleet-sync` in a Claude Code session with this repo. Claude reads
every cloud environment with its environment tools (no shell command can), rewrites
`fleet/inventory.json` with names and ids only, regenerates, runs the Yen checks, and opens a PR with
the drift: new or removed environments, network changes, new variable names (a variable that its role
doesn't name fails `secret-not-in-role`), and setup-script drift. Pushing a generated setup script back
to claude.ai is `update_environment`, which always asks you first.

**Live state (session → state repo → session).**

```bash
fleetrc snapshot [<state-repo>] [--env NAME] [--transcripts] [--commit]
fleetrc restore  <state-repo>/snapshots/<env>/<time>-<session>
```

The state repo is [indeterminate-systems/fleetrc-sync-store](https://github.com/indeterminate-systems/fleetrc-sync-store)
(formerly `mirrord-environments`): by default `fleetrc snapshot` writes to `$FLEETRC_STATE`, else to the
session's `fleetrc-sync-store` checkout (or a `mirrord-environments` one).
Attach that repo to a session to snapshot from it. A snapshot keeps, for every git checkout under `$FLEETRC_WORKSPACE` (default `/home/user`): unpushed
commits as a git bundle, uncommitted changes as a patch, and untracked files (up to 5 MB each). It also
keeps `fleetrc status`, the Nix profiles' contents, toolchain versions, and Claude's memory and settings
from `~/.claude` (session transcripts only with `--transcripts`). Before keeping anything it searches
every file, and every unpushed commit, for the values of the session's secret-looking variables
(`*TOKEN*`, `*SECRET*`, `*API_KEY*`, ...). One hit discards the snapshot. `restore` fast-forwards to the
saved commits (or puts them on a `fleetrc-restored-<time>` branch if the checkout moved on), re-applies
the patch with `--3way`, and copies untracked files and memory back without overwriting anything.

## Bootstrap

Each generated setup script first downloads the role's pin from the cache (above). If the role isn't
pinned yet, it uses the session's checkout of this repo (`./000.02-fleetrc`, cloned before setup runs),
or else tries `git clone` into `/opt/fleetrc`, then runs `nix-build -A rc` and `fleetrc apply <role>`.
Either way, `apply`:

- installs the role into `/nix/var/nix/profiles/fleetrc`
- puts that profile on PATH by hooking `/etc/profile.d/fleetrc.sh` into the top of `/etc/bash.bashrc`
- records the role in `/etc/fleetrc`

The script **never fails the session**. On any problem it warns and exits 0. Setup scripts can't
read secrets: `fleetrc status` checks at session time that the role's secrets are set.

## Findings

Tested 2026-11-20 on Nix-Portable unless noted.

- Nickel 1.18.0 and npins 0.5.1 come from the nixpkgs channel cache.
- `npins add git` on a github.com URL still auto-detects GitHub and fetches an archive tarball, which returns
  403. Pass `--forge none`.
- Yen (`vic/yen`) is builtins-only, so it evaluates flake-less from the git pin. Since Yen 1.0 (pinned
  2026-12-05) the entry is `(import yen).eval [ modules ]`, the root kind is the built-in `yen.kinds.root`,
  types live under `yen.types`, and a violation is a record whose `atom` is `[ "bad" <rule> <scope ids> ]`.
- In Nickel, record fields are recursive: `{ repo = repo }` is infinite recursion. Give `let` bindings
  names that differ from the fields.
- organist is skipped. Its last real commit was 2024-10, and `nix-shell -A shell` covers the dev shell.
- The repo is **private**, so a fresh `git clone` from a setup script only works when the session
  already has the repo attached. To make every environment self-bootstrapping, either attach the repo to
  the sessions or make it public.

## More

- [docs/kickoff.md](docs/kickoff.md): goal, terms, proposed stack, constraints
- [docs/nix-portable-inventory.md](docs/nix-portable-inventory.md): what a cloud session actually has
- [recipes/nixos-in-docker](recipes/nixos-in-docker): real NixOS (systemd PID 1) inside a session
- [recipes/dungeon-git](recipes/dungeon-git): vic/dungeon over git, with the GitHub-tarball shim
- [tools/lock-github-to-git.sh](tools/lock-github-to-git.sh): rewrite flake.lock github nodes to git

## Experimental: kiri-lite

`nix-build -A kiri` builds [kiri](https://github.com/vic/kiri)'s engine (no GTK window) from source, about 3 minutes uncached.
In a session (2026-11-19) `kiri daemon` answered the Docker API in about 0.1 s using about 6 MB RAM, where dockerd takes several seconds.
Running containers failed, though (`guest stopped before connecting: the agent exited: exit status: 1`), and the session's VM
died twice while booting the NixOS image with it. So kiri is **not** wired into `bin/rc`. Debug it on a real Linux machine first.
