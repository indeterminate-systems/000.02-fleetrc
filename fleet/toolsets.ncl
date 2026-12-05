# Toolsets that roles are built from (pattern: vix yen-modules/envs/langs.nix).
let S = import "schema.ncl" in
{
  base | S.Toolset = {
    description = "Everyday tools every session gets, and the hosts the fleetrc bootstrap itself uses.",
    packages = ["git", "jq", "ripgrep", "fd", "curl", "htop"],
    provides = ["git", "jq", "rg", "fd", "curl", "htop"],
    needs_hosts = ["cache.nixos.org", "channels.nixos.org", "releases.nixos.org", "github.com"],
  },

  pins | S.Toolset = {
    description = "Pinning and formatting the Nix sources (npins, nixfmt).",
    packages = ["npins", "nixfmt"],
    provides = ["npins", "nixfmt"],
  },

  nix | S.Toolset = {
    description = "Nix and Nickel authoring: language server, build output, binary cache, shell lint.",
    packages = ["nickel", "nls", "nix-output-monitor", "cachix", "shellcheck"],
    provides = ["nickel", "nls", "nom", "cachix", "shellcheck"],
  },

  fly | S.Toolset = {
    description = "Deploy to Fly.io with flyctl.",
    packages = ["flyctl"],
    provides = ["flyctl"],
    secrets = ["FLY_API_TOKEN"],
    needs_hosts = ["api.fly.io"],
  },
}
