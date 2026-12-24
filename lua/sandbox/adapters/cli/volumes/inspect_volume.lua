---@module 'sandbox.adapters.cli.volumes.inspect_volume'
--- CLI Adapter (docker, podman, nerdctl): Function to inspect a volume
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local run_argv = require("sandbox.util.run_argv")

  local M = {}

  --- Inspect a specific volume and return its detailed metadata
  --- @param name string
  --- @param on_done? fun(result: table) Optional: when given, runs asynchronously (with a progress
  ---        indicator) and delivers exactly the value the synchronous form returns.
  --- @return table|string[]: Volume metadata as a table, or error message as string[]
  function M.inspect_volume(name, on_done)
    return run_argv.captured({ bin, "volume", "inspect", name }, function(ok, output)
      -- Before decoding: a failed call hands over an error message, which is no JSON
      if not ok then
        return { "[sandbox.nvim] Error inspecting volume:\n" .. output }
      end

      local decode_ok, result = pcall(vim.fn.json_decode, output)
      if not decode_ok or type(result) ~= "table" then
        return { "[sandbox.nvim] Invalid JSON output:\n" .. output }
      end

      if result[1] == nil then
        return { "[sandbox.nvim] Error inspecting volume:\n" .. output }
      end

      return result[1]
    end, on_done, { stdout_only = true })
  end

  return M
end

return Shared
