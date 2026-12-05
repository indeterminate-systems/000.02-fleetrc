# Environments = what claude.ai has (fleet/inventory.json, written by fleet sync, never by hand)
#              + what we intend (below: role, managed, notes).
# An environment that shows up in the inventory without an entry here is recorded as
# inventory-only. An entry here whose environment is gone from the inventory is an error.
let S = import "schema.ncl" in
let inventory = (import "inventory.json").environments in

let intent = {
  "Nix-Portable" = {
    role = "nix",
    # The setup script held only this list of hosts as comments before fleetrc took over.
    notes = [
      "hosts listed in the previous setup script:",
      "huggingface.co *.huggingface.co *.hf.co registry.ollama.ai ollama.com",
      "github.com api.github.com objects.githubusercontent.com typesafe.ai docs.typesafe.ai",
    ],
  },
  # Its role was removed (PR #2), so it is inventory-only until it gets a new one.
  "typst+Cloudflare" = { managed = false },
  "xD-dev" = {
    role = "base",
    # No variables, unrestricted network: the base role needs no secrets and no extra hosts.
    notes = ["no setup script before fleetrc"],
  },
  "xdgprobe" = { managed = false },
  "Default" = { managed = false },
} in

let gone = intent |> std.record.fields |> std.array.filter (fun n => !(std.record.has_field n inventory)) in
if gone != [] then
  std.fail_with "fleet/environments.ncl names environments that are not in inventory.json: %{std.string.join ", " gone}"
else
  inventory |> std.record.map (fun name observed =>
    # JSON has no enums: "limited" becomes 'limited for the Network contract
    let observed = std.record.update "network" (std.string.to_enum observed.network) observed in
    (observed & (if std.record.has_field name intent then intent."%{name}" else { managed = false }))
    | S.Environment)
