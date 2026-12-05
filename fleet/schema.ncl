# Contracts for the fleet. Everything in roles.ncl / environments.ncl is checked against these
# when `nickel export` runs, so a typo or a missing field fails before anything is generated.
{
  NonEmpty = std.contract.from_predicate (fun s => std.is_string s && s != ""),
  EnvVarName = std.contract.from_predicate (fun s =>
    std.is_string s && std.string.is_match "^[A-Z_][A-Z0-9_]*$" s),
  HostName = std.contract.from_predicate (fun s =>
    std.is_string s && std.string.is_match "^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$" s),

  # A toolset: one concern, after vix's yen-modules/envs/langs.nix. Secrets and hosts belong to the
  # toolset that uses them, so a role only gets a secret by including something that needs it
  # (vix: topology/secrets.nix + agent/invariants.nix `secrets-need-trusted`).
  Toolset = {
    description | String,
    # nixpkgs attribute names
    packages | Array NonEmpty,
    # binaries the toolset promises; `role.<name>` fails to build if one is missing (vix: checks/infra.nix)
    provides | Array NonEmpty,
    # names of the secrets (environment variables) it uses. Values never live here.
    secrets | Array EnvVarName | default = [],
    # hosts it needs when the environment's network is "limited"
    needs_hosts | Array HostName | default = [],
  },

  # A role: what a session started from an environment should end up with. main.ncl derives its
  # tools, provides, secrets and needs_hosts from the toolsets.
  Role = {
    description | String,
    toolsets | Array NonEmpty,
  },

  Network = [| 'unrestricted, 'limited |],

  # An environment as saved on claude.ai. `managed = false` means inventory only: recorded, not
  # deployed and not checked by the Yen rules yet.
  Environment = {
    id | String,
    managed | Bool | default = true,
    role | String | optional,
    network | Network,
    allowed_hosts | Array HostName | default = [],
    allow_package_managers | Bool | default = true,
    # env var NAMES actually saved on the environment (from get_environment; values are never read)
    env_var_names | Array EnvVarName | default = [],
    has_setup_script | Bool | default = false,
    notes | Array String | default = [],
  },
}
