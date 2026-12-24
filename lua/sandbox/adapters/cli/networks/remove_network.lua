---@module 'sandbox.adapters.cli.networks.remove_network'
--- CLI Adapter (docker, podman, nerdctl): Function to remove a network
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local M = {}

  --- Remove a specific network by name
  --- @param name string
  --- @param on_done? fun(ok: boolean, err: string|nil)
  function M.remove_network(name, on_done)
    require("sandbox.util.job_action")({ bin, "network", "rm", name }, on_done)
  end

  return M
end

return Shared
