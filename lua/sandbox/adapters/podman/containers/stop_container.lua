---@module 'sandbox.adapters.podman.containers.stop_container'
--- Podman Adapter: Function to stop a container

local M = {}

--- Stop a specific container
--- @param container_id string: ID or name of the container to stop
--- @param on_done? fun(ok: boolean, err: string|nil)
function M.stop_container(container_id, on_done)
  require("sandbox.util.job_action")({ "podman", "stop", "--timeout", "1", container_id }, on_done)
end

return M
