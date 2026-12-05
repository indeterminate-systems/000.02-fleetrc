---
description: Refresh fleet/inventory.json from the live claude.ai environment settings, regenerate, check, and report drift
---

Refresh the fleet's record of what claude.ai actually has. Only Claude can do this: the environment
settings come from the `list_environments` and `get_environment` tools, which no shell command reaches.

1. Call `list_environments`. Keep entries with `kind == "anthropic_cloud"`. Bridge environments
   (`kind == "bridge"`) are someone's own computer, not a cloud sandbox, so leave them out.
2. Call `get_environment` once for each kept environment (and once with no id, for this session's own
   environment, which also returns its setup script).
3. Rewrite `fleet/inventory.json`, with the same shape it has now:
   - `captured_at`: today's date (YYYY-MM-DD); `source`: a short note on where it was run from
   - per environment, keyed by its name: `id`, `network` (`unrestricted` or `limited`), and for
     `limited` also `allowed_hosts` and `allow_package_managers`; `env_var_names` (use `[]` when
     the tool returns null); `has_setup_script`
   - names and ids only. Never write a variable's value, a network secret's value, or a description.
4. If an environment disappeared, remove its entry from `intent` in `fleet/environments.ncl` too, and
   say so. A new environment needs no edit: it is recorded as inventory-only.
5. Run `nix-shell -A shell --run ./generate`, then `nix-build -A check -A tests`.
6. Drift in the setup script: for this session's environment, if it is managed, compare the setup script
   `get_environment` returned with `generated/setup/<slug>.sh`. If they differ, show the diff. Fixing
   it means `update_environment` with the generated script, which always asks the user to approve, so
   only propose it.
7. Commit on a branch (`fleet sync: <date>`) and open a PR. Its body lists what changed: environments
   added or removed, network changes, new or removed variable names, Yen violations, setup-script drift.
