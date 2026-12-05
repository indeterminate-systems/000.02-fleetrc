# Roles: what a session started from an environment ends up with.
# `tools` are nixpkgs attribute names. Nix-only extras (NixOS modules, Hjem files, Home Manager
# modules) for a role live in roles/default.nix under the same name.
let S = import "schema.ncl" in
let base_tools = ["git", "jq", "ripgrep", "fd", "curl", "htop", "npins", "nixfmt"] in
let nix_hosts = ["cache.nixos.org", "channels.nixos.org", "releases.nixos.org", "github.com"] in
{
  base | S.Role = {
    description = "Everyday tools every session gets.",
    tools = base_tools,
    needs_hosts = nix_hosts,
  },

  nix | S.Role = {
    description = "Nix work: building roles, pins, Nickel, NixOS-in-Docker experiments.",
    tools = base_tools @ ["nickel", "nls", "nix-output-monitor", "cachix", "shellcheck"],
    # FLY_API_TOKEN is already saved on Nix-Portable; naming it here is what makes that legal.
    secrets = ["FLY_API_TOKEN"],
    needs_hosts = nix_hosts,
  },
}
