---@module 'sandbox.adapters.cli.networks.list_networks'
--- CLI Adapter (docker, podman, nerdctl): Function to list all networks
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

  --- List all local networks
  --- @param on_done? fun(...) Optional: when given, runs asynchronously (with a progress indicator) and
  ---        delivers exactly the values the synchronous form returns. The user command and `<Tab>`
  ---        completion (which keeps the names in a cache) pass it.
  --- @param opts? Sandbox.ExecOpts Only meaningful with `on_done`.
  --- @return table[]|nil networks, string|nil err
  function M.list_networks(on_done, opts)
    local function finish(ok, output)
      if not ok then
        return nil, output
      end

      local networks = {}
      local decode_errors = {}
      for _, line in ipairs(vim.split(output, "\n", { trimempty = true })) do
        local decode_ok, network = decode(line)
        if decode_ok and type(network) == "table" then
          -- docker and nerdctl write `ID`/`Name`/..., podman its own lower-case keys.
          table.insert(networks, {
            id = network.ID or network.id or "<no id>",
            name = network.Name or network.name or "<no name>",
            driver = network.Driver or network.driver or "<no driver>",
            scope = network.Scope or network.scope or "",
          })
        else
          table.insert(decode_errors, tostring(line))
        end
      end

      if #decode_errors > 0 then
        return networks, "JSON decode error(s):\n" .. table.concat(decode_errors, "\n")
      end

      return networks, nil
    end

    return run_argv.captured(
      { bin, "network", "ls", "--format", "{{json .}}" },
      finish,
      on_done,
      vim.tbl_extend("force", opts or {}, { stdout_only = true })
    )
  end

  return M
end

return Shared
