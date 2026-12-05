# Each rule must fire on the mistake it exists for. A clean fleet alone proves nothing.
{
  yen,
  lib,
  fleet,
  runCommand,
}:
let
  verdictOf =
    f:
    (import ./check.nix {
      inherit yen lib runCommand;
      fleet = f;
    }).verdict;
  withEnv = name: env: lib.recursiveUpdate fleet { environments.${name} = env; };
  base = {
    managed = true;
    allowed_hosts = [ ];
    allow_package_managers = true;
    notes = [ ];
    id = "test";
  };
  cases = {
    clean = {
      got = verdictOf fleet;
      want = {
        ok = true;
        violations = [ ];
        incomplete = [ ];
        errors = [ ];
      };
    };
    # a Cloudflare token pasted into an environment whose role is `nix`
    secret-leak = {
      got = verdictOf (
        withEnv "leaky" (
          base
          // {
            role = "nix";
            network = "unrestricted";
            env_var_names = [
              "FLY_API_TOKEN"
              "CLOUDFLARE_API_TOKEN"
            ];
          }
        )
      );
      want = {
        ok = false;
        incomplete = [ ];
        errors = [ ];
        violations = [
          [
            "bad"
            "secret-not-in-role"
            "env:leaky"
            "secret:CLOUDFLARE_API_TOKEN"
          ]
        ];
      };
    };
    # a limited environment for the nix role that forgot channels.nixos.org
    network-gap = {
      got = verdictOf (
        withEnv "tight" (
          base
          // {
            role = "nix";
            network = "limited";
            env_var_names = [ "FLY_API_TOKEN" ];
            allowed_hosts = [
              "api.fly.io"
              "cache.nixos.org"
              "releases.nixos.org"
              "github.com"
            ];
          }
        )
      );
      want = {
        ok = false;
        incomplete = [ ];
        errors = [ ];
        violations = [
          [
            "bad"
            "network-misses-role-host"
            "env:tight"
            "nethost:channels.nixos.org"
          ]
        ];
      };
    };
    # a nix-role environment whose FLY_API_TOKEN was never saved
    secret-missing = {
      got = verdictOf (
        withEnv "half" (
          base
          // {
            role = "nix";
            network = "unrestricted";
            env_var_names = [ ];
          }
        )
      );
      want = {
        ok = false;
        incomplete = [ ];
        errors = [ ];
        violations = [
          [
            "bad"
            "role-secret-missing"
            "env:half"
            "secret:FLY_API_TOKEN"
          ]
        ];
      };
    };
  };
  failed = lib.filterAttrs (_: c: c.got != c.want) cases;
in
if failed == { } then
  runCommand "fleetrc-yen-tests" { }
    "echo ${lib.escapeShellArg (toString (lib.attrNames cases))} passed > $out"
else
  throw "fleetrc: Yen rule tests failed:\n${
    builtins.toJSON (lib.mapAttrs (_: c: { inherit (c) got want; }) failed)
  }"
