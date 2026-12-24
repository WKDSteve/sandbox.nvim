---@module 'sandbox.adapters.cli.containers.stats_container'
--- CLI Adapter (docker, podman, nerdctl): Function to get a one-shot resource usage snapshot of a container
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

  --- Get a one-shot CPU/memory/network/block-IO snapshot of a container
  --- @param container_id string: ID or name of the container
  --- @param on_done? fun(...) Optional: when given, runs asynchronously and
  ---        delivers exactly the values the synchronous form returns.
  --- @return string[]|nil lines, string|nil err
  function M.stats_container(container_id, on_done)
    local argv = { bin, "stats", "--no-stream", container_id }

    -- Optional async path. `run_blocking_captured` blocks the UI thread for
    -- the whole round-trip to the container daemon, which for this command is
    -- long enough to feel (100-500ms typically, more with Docker Desktop on
    -- Windows). Passing `on_done` runs it through `run_async_captured`
    -- instead; the parsing is shared between both paths, so the synchronous
    -- contract is unchanged for callers that pass nothing.
    local function parse(ok, output)
      if not ok then
        return nil, output
      end

      return vim.split(output, "\n", { plain = true }), nil
    end

    if on_done then
      run_argv.run_async_captured(argv, function(ok, output)
        on_done(parse(ok, output))
      end, { stdout_only = true }) -- as the synchronous form: a warning on stderr is no part of the table
      return
    end

    return parse(run_argv.run_blocking_captured(argv))
  end

  return M
end

return Shared
