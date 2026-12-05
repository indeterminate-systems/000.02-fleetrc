# Toolsets roles are built from. The package choices follow vix's yen-modules
# (envs/langs.nix, user/dev/*.nix), trimmed to what a cloud session needs.
let S = import "schema.ncl" in
{
  base | S.Toolset = {
    description = "Always present: version control, JSON, and the hosts the fleetrc bootstrap itself uses.",
    packages = ["git", "jq"],
    provides = ["git", "jq"],
    needs_hosts = ["cache.nixos.org", "releases.nixos.org", "github.com"],
  },

  nix | S.Toolset = {
    description = "Nix authoring: pins, formatting, linting, language servers (vix envs/langs.nix `nix`).",
    packages = ["npins", "nixfmt", "nixd", "nil", "statix", "deadnix", "shellcheck"],
    provides = ["npins", "nixfmt", "nixd", "nil", "statix", "deadnix", "shellcheck"],
    needs_hosts = ["channels.nixos.org"],
  },

  nickel | S.Toolset = {
    description = "Nickel, the language fleet/*.ncl is written in.",
    packages = ["nickel"],
    provides = ["nickel"],
  },

  node | S.Toolset = {
    description = "Node toolchain (vix envs/langs.nix `node`, without yarn/bun).",
    packages = ["nodejs", "pnpm", "typescript"],
    provides = ["node", "npm", "pnpm", "tsc"],
    needs_hosts = ["registry.npmjs.org"],
  },

  typst | S.Toolset = {
    description = "Typst document compiler.",
    packages = ["typst"],
    provides = ["typst"],
    needs_hosts = ["packages.typst.org"],
  },

  cloudflare | S.Toolset = {
    description = "Deploy to Cloudflare with wrangler.",
    packages = ["wrangler"],
    provides = ["wrangler"],
    secrets = ["CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN"],
    needs_hosts = ["api.cloudflare.com"],
  },

  fly | S.Toolset = {
    description = "Deploy to Fly.io with flyctl.",
    packages = ["flyctl"],
    provides = ["flyctl"],
    secrets = ["FLY_API_TOKEN"],
    needs_hosts = ["api.fly.io"],
  },
}
