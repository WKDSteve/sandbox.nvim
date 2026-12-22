---@module 'sandbox.adapters.cli.containers.follow_logs'
--- CLI Adapter (docker, podman, nerdctl): Stream a container's logs live (`docker logs -f <id>`)
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local stream_lines = require("sandbox.util.stream_lines")

  local M = {}

  --- Stream logs for a container until stopped or the process exits.
  --- @param container_id string
  --- @param on_line fun(line: string)
  --- @param on_exit? fun(code: integer|nil)
  --- @return table handle with a `:stop()` method
  function M.follow_logs(container_id, on_line, on_exit)
    return stream_lines({ bin, "logs", "-f", container_id }, function(lines)
      for _, line in ipairs(lines) do
        on_line(line)
      end
    end, function(code, spawn_error)
      if spawn_error then
        on_line("-- failed to start log stream: " .. spawn_error .. " --")
      end
      if on_exit then
        on_exit(code)
      end
    end)
  end

  return M
end

return Shared
