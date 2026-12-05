# Nix-only extras per role. Packages, secrets and hosts come from fleet/roles.ncl; a role named
# here must exist there. Each entry may set:
#   home     = <Home Manager module>
#   nixos    = <NixOS module>
#   hjemFiles = [ <Hjem manifest file entries> ]
{ pkgs }:
{
  nix = {
    nixos = {
      services.openssh.enable = true;
    };
  };
}
