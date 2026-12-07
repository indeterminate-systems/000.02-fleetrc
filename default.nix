# fleetrc entry point (no flakes). Roles and environments are defined in fleet/*.ncl and exported
# to generated/fleet.json by ./generate. Pins live in ./npins (nixpkgs is a channel pin; git pins
# are fetched with git, never as GitHub tarballs).
#
#   nix-build -A rc                        the `fleetrc` command the setup scripts run
#   nix-build -A role.<role>               tool profile + fleetrc (what `fleetrc apply` installs)
#   nix-build -A roles.<role>.profile      packages for a session, no init        (bin/rc profile)
#   nix-build -A roles.<role>.home         Home Manager activation package         (bin/rc home)
#   nix-build -A roles.<role>.hjem         Hjem standalone config                  (bin/rc hjem)
#   nix-build -A roles.<role>.nixos        NixOS container system (systemd)        (bin/rc nspawn|docker)
#   nix-build -A roles.<role>.oci          OCI image of that system, docker-loadable
#   nix-build -A check                     Yen fleet rules (fails on any violation)
#   nix-build -A tests                     each Yen rule fires on the mistake it exists for
#   nix-shell -A shell                     Nickel, npins, jq, nixfmt, shellcheck
{
  sources ? import ./npins,
  system ? builtins.currentSystem,
  pkgs ? import sources.nixpkgs { inherit system; },
}:
let
  inherit (pkgs) lib;
  fleet = lib.importJSON ./generated/fleet.json;
  extras = import ./roles { inherit pkgs; };
  hjemCli = pkgs.callPackage "${sources.hjem}/cli/package.nix" { };
  kiri = pkgs.callPackage ./pkgs/kiri.nix { src = sources.kiri; };

  unknownExtras = lib.subtractLists (lib.attrNames fleet.roles) (lib.attrNames extras);

  rc = pkgs.writeShellApplication {
    name = "fleetrc";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.git
      pkgs.gnugrep
      pkgs.gnused
      pkgs.findutils
    ];
    text = builtins.readFile ./nix/fleetrc.sh;
  };

  mkRole =
    name: spec:
    let
      def = extras.${name} or { };
      packages = map (attr: lib.getAttrFromPath (lib.splitString "." attr) pkgs) spec.tools;

      profile = pkgs.buildEnv {
        name = "fleetrc-${name}";
        paths = packages;
        pathsToLink = [
          "/bin"
          "/share"
          "/etc"
          "/lib"
        ];
        ignoreCollisions = true;
        passthru = { inherit spec; };
      };

      home =
        (import "${sources.home-manager}/modules" {
          inherit pkgs;
          configuration = {
            home.username = "root";
            home.homeDirectory = "/root";
            home.stateVersion = "25.11";
            home.packages = packages;
            imports = [ (def.home or { }) ];
          };
        }).activationPackage;

      # Hjem standalone: `hjem standalone switch --config <this file>` links files and
      # installs packages into ~/.local/state/hjem/standalone/current-profile.
      hjem = pkgs.writeText "fleetrc-${name}-hjem.nix" ''
        let fleet = import ${toString ./.} { };
        in {
          manifest = { version = 3; files = fleet.roles.${name}.hjemFiles; };
          packages = fleet.roles.${name}.packages;
        }
      '';
      hjemFiles = def.hjemFiles or [ ];

      nixosEval = import "${sources.nixpkgs}/nixos/lib/eval-config.nix" {
        inherit system;
        modules = [
          ./nixos/container.nix
          {
            networking.hostName = "fleetrc-${name}";
            environment.systemPackages = packages;
          }
          (def.nixos or { })
        ];
      };
      nixos = nixosEval.config.system.build.toplevel;

      oci = import ./nixos/oci.nix { inherit pkgs name nixos; };
    in
    {
      inherit
        name
        spec
        packages
        profile
        home
        hjem
        hjemFiles
        nixos
        oci
        ;
    };

  roles =
    assert lib.assertMsg (
      unknownExtras == [ ]
    ) "roles/default.nix has extras for roles not in fleet/roles.ncl: ${toString unknownExtras}";
    lib.mapAttrs mkRole fleet.roles;

  # What `fleetrc apply <role>` installs: the role's tools plus the fleetrc command itself.
  role = lib.mapAttrs (
    name: r:
    pkgs.buildEnv {
      name = "fleetrc-role-${name}";
      paths = [ rc ] ++ r.packages;
      # fail the build if a binary one of the role's toolsets promises is missing
      # (vix checks/infra.nix: model facts verified against what was built)
      postBuild = ''
        # the role's spec travels with it, so `fleetrc apply --path` needs no evaluation
        cp ${pkgs.writeText "fleetrc-spec-${name}.json" (builtins.toJSON r.spec)} $out/fleetrc-spec.json
        missing=""
        for b in ${lib.escapeShellArgs r.spec.provides}; do
          [ -x "$out/bin/$b" ] || missing="$missing $b"
        done
        if [ -n "$missing" ]; then
          echo "fleetrc: role ${name} does not provide:$missing" >&2
          exit 1
        fi
      '';
      passthru.spec = r.spec;
    }
  ) roles;

  yen = pkgs.callPackage ./nix/yen/check.nix {
    yen = sources.yen;
    inherit fleet;
  };
in
{
  inherit
    pkgs
    sources
    hjemCli
    kiri
    fleet
    rc
    roles
    role
    ;
  check = yen.drv;
  tests = pkgs.callPackage ./nix/yen/tests.nix {
    yen = sources.yen;
    inherit fleet;
  };
  yenVerdict = yen.verdict;
  shell = pkgs.mkShell {
    packages = [
      pkgs.nickel
      pkgs.npins
      pkgs.jq
      pkgs.nixfmt
      pkgs.shellcheck
    ];
  };
}
