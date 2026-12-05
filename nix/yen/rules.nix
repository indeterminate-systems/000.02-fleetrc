# Fleet rules. Each is a mistake no single environment can see on its own.
# Derived relations first (vix: agent/invariants.nix `yen.relations`), then the invariants over them.
{ yen, ... }:
let
  inherit (yen.facts) env role toolset;
  inherit (yen.relations) role-secret role-needs;
in
{
  # a role uses a secret / needs a host when one of its toolsets does
  yen.relations.role-secret =
    {
      R,
      S,
      T,
    }:
    {
      head = role-secret R S;
      pos = [
        (role.toolsets R T)
        (toolset.secrets T S)
      ];
    };
  yen.relations.role-needs =
    {
      R,
      H,
      T,
    }:
    {
      head = role-needs R H;
      pos = [
        (role.toolsets R T)
        (toolset.needs T H)
      ];
    };

  # A secret is saved on an environment only if a toolset of its role uses it.
  yen.invariants.secret-not-in-role =
    {
      E,
      S,
      R,
    }:
    {
      bad = [
        E
        S
      ];
      pos = [
        (env.secrets E S)
        (env.role E R)
      ];
      neg = [ (role-secret R S) ];
    };

  # Every secret the role's toolsets use is saved on the environment (the reverse direction).
  yen.invariants.role-secret-missing =
    {
      E,
      S,
      R,
    }:
    {
      bad = [
        E
        S
      ];
      pos = [
        (env.role E R)
        (role-secret R S)
      ];
      neg = [ (env.secrets E S) ];
    };

  # On a limited network, every host the role needs is on the environment's allowlist.
  yen.invariants.network-misses-role-host =
    {
      E,
      R,
      H,
    }:
    {
      bad = [
        E
        H
      ];
      pos = [
        (env.network E "limited")
        (env.role E R)
        (role-needs R H)
      ];
      neg = [ (env.allows E H) ];
    };
}
