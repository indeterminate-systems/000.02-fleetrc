let S = import "schema.ncl" in
{
  nix | S.Role = {
    description = "Nix work: building roles, pins, Nickel, NixOS-in-Docker experiments.",
    # fly: FLY_API_TOKEN is saved on Nix-Portable, so the role carries the tool that uses it.
    toolsets = ["base", "nix", "nickel", "fly"],
  },

  typst-cloudflare | S.Role = {
    description = "Typst documents published through Cloudflare (wrangler).",
    toolsets = ["base", "typst", "node", "cloudflare"],
  },
}
