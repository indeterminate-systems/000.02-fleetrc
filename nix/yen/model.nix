# The fleet as Yen data, generated from generated/fleet.json (which Nickel exports).
# Only managed environments are modelled; inventory-only ones are left out until they get a role.
fleet:
{ yen, ... }:
let
  inherit (builtins)
    attrValues
    filter
    listToAttrs
    concatMap
    mapAttrs
    ;
  uniq =
    l:
    builtins.attrNames (
      listToAttrs (
        map (n: {
          name = n;
          value = null;
        }) l
      )
    );
  managed = filterAttrs (_: e: e.managed) fleet.environments;
  filterAttrs =
    f: s:
    listToAttrs (
      filter (x: f x.name x.value) (
        map (n: {
          name = n;
          value = s.${n};
        }) (builtins.attrNames s)
      )
    );
  # toolsets are a kind of their own (vix envs/langs.nix: "zero string enums"); a role reaches
  # secrets and hosts only through them
  sets = attrValues fleet.toolsets;
  envs = attrValues managed;
  allSecrets = uniq (concatMap (t: t.secrets) sets ++ concatMap (e: e.env_var_names) envs);
  allHosts = uniq (concatMap (t: t.needs_hosts) sets ++ concatMap (e: e.allowed_hosts) envs);
  named =
    names: v:
    listToAttrs (
      map (n: {
        name = n;
        value = v;
      }) names
    );
in
{
  yen.kinds.root.spawns = {
    toolset = _: yen.toolset;
    role = _: yen.role;
    env = _: yen.env;
    secret = _: yen.secret;
    nethost = _: yen.nethost;
  };
  yen.kinds.secret = { };
  yen.kinds.nethost = { };
  yen.kinds.toolset.fields = {
    secrets = yen.types.listOf yen.kinds.secret;
    needs = yen.types.listOf yen.kinds.nethost;
  };
  yen.kinds.role.fields.toolsets = yen.types.listOf yen.kinds.toolset;
  # network is "unrestricted" or "limited"; Nickel's Network contract already enforces that.
  yen.kinds.env.fields = {
    role = yen.kinds.role;
    network = yen.types.str;
    secrets = yen.types.listOf yen.kinds.secret;
    allows = yen.types.listOf yen.kinds.nethost;
  };

  yen.secret = named allSecrets { };
  yen.nethost = named allHosts { };
  yen.toolset = mapAttrs (_: t: {
    secrets = map (s: yen.secret.${s}) t.secrets;
    needs = map (h: yen.nethost.${h}) t.needs_hosts;
  }) fleet.toolsets;
  yen.role = mapAttrs (_: r: { toolsets = map (t: yen.toolset.${t}) r.toolsets; }) fleet.roles;
  yen.env = mapAttrs (_: e: {
    role = yen.role.${e.role};
    network = e.network;
    secrets = map (s: yen.secret.${s}) e.env_var_names;
    allows = map (h: yen.nethost.${h}) e.allowed_hosts;
  }) managed;
}
