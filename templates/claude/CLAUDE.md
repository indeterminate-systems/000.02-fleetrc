# Cloud session

This session runs in a Claude cloud environment managed by fleetrc
(indeterminate-systems/000.02-fleetrc).

- The environment's tools come from its fleetrc role: run `fleetrc status` to see the role, its tools
  and which of its secrets are set.
- The container is thrown away when the session ends. Before stopping, keep unpushed work with
  `fleetrc snapshot --commit` (it writes to the mirrord-environments checkout) and push that repo, or push your branches.
- Never print or commit the value of an environment variable.
