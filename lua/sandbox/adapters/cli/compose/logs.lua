---@module 'sandbox.adapters.cli.compose.logs'
--- CLI Adapter (docker, podman, nerdctl): Show logs for a compose project
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local run_argv = require("sandbox.util.run_argv")
  local compose_override = require("sandbox.util.compose_override")

  local M = {}

  --- @param file string|string[] path to the compose file, or several (merged in this order)
  --- @param on_done? fun(lines: string[]|nil, err: string|nil) Optional: when given, runs asynchronously (with
  ---        a progress indicator) and delivers exactly the values the synchronous form returns.
  --- @return string[]|nil lines, string|nil err
  function M.logs(file, on_done)
    return run_argv.captured(compose_override.argv(bin, file, "logs"), function(ok, output)
      if not ok then
        return nil, output
      end
      return vim.split(output, "\n", { plain = true }), nil
    end, on_done, { stdout_only = true })
  end

  --- Hand the logs over while the command runs, instead of all at once at its end.
  --- @param file string|string[] path to the compose file, or several (merged in this order)
  --- @param opts { follow?: boolean } `follow`: keep running and wait for new lines (`logs -f`)
  --- @param on_lines fun(lines: string[]) what the command wrote to stdout, as it comes
  --- @param on_exit fun(code: integer|nil, err: string|nil) `err` is what it wrote to stderr (a daemon
  ---        warning is there on success too), or why it did not start (`code` is nil then)
  --- @return Sandbox.StreamHandle
  function M.logs_stream(file, opts, on_lines, on_exit)
    local argv = compose_override.argv(bin, file, "logs")
    if opts.follow then
      argv[#argv + 1] = "-f"
    end
    local err_lines = {} ---@type string[]
    return require("sandbox.util.stream_lines")(argv, function(lines, stream)
      if stream == "stdout" then
        on_lines(lines)
      else
        vim.list_extend(err_lines, lines)
      end
    end, function(code, spawn_error)
      on_exit(code, spawn_error or table.concat(err_lines, "\n"))
    end)
  end

  return M
end

return Shared
