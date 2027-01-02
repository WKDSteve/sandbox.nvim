---@module 'sandbox.adapters.cli.volumes.list_volumes'
--- CLI Adapter (docker, podman, nerdctl): Function to list all volumes
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local run_argv = require("sandbox.util.run_argv")
  local decode = require("sandbox.util.json")

  local M = {}

  --- List all local volumes
  --- @param on_done? fun(...) Optional: when given, runs asynchronously (with a progress indicator) and
  ---        delivers exactly the values the synchronous form returns. The user command and `<Tab>`
  ---        completion (which keeps the names in a cache) pass it.
  --- @param opts? Sandbox.ExecOpts Only meaningful with `on_done`.
  --- @return table[]|nil volumes, string|nil err
  function M.list_volumes(on_done, opts)
    local function finish(ok, output)
      if not ok then
        return nil, output
      end

      local volumes = {}
      local decode_errors = {}
      for _, line in ipairs(vim.split(output, "\n", { trimempty = true })) do
        local decode_ok, volume = decode(line)
        if decode_ok and type(volume) == "table" then
          table.insert(volumes, {
            name = volume.Name or "<no name>",
            driver = volume.Driver or "<no driver>",
            mountpoint = volume.Mountpoint or "",
          })
        else
          table.insert(decode_errors, tostring(line))
        end
      end

      if #decode_errors > 0 then
        return volumes, "JSON decode error(s):\n" .. table.concat(decode_errors, "\n")
      end

      return volumes, nil
    end

    return run_argv.captured(
      { bin, "volume", "ls", "--format", "{{json .}}" },
      finish,
      on_done,
      vim.tbl_extend("force", opts or {}, { stdout_only = true })
    )
  end

  return M
end

return Shared
