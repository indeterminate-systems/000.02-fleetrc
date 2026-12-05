# Roles: what a session started from an environment ends up with, as a list of toolsets
# (fleet/toolsets.ncl). Nix-only extras (NixOS modules, Hjem files, Home Manager modules) for a
# role live in roles/default.nix under the same name.
let S = import "schema.ncl" in
{
  base | S.Role = {
    description = "Everyday tools every session gets.",
    toolsets = ["base", "pins"],
  },

  nix | S.Role = {
    description = "Nix work: building roles, pins, Nickel, NixOS-in-Docker experiments.",
    # fly: FLY_API_TOKEN is saved on Nix-Portable, so the role carries the tool that uses it.
    toolsets = ["base", "pins", "nix", "fly"],
  },
}
