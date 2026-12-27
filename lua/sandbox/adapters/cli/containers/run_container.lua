---@module 'sandbox.adapters.cli.containers.run_container'
--- CLI Adapter (docker, podman, nerdctl): Function to create and start a new container
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local M = {}

  --- Create and start a new container, detached
  --- @param opts Sandbox.RunOpts
  --- @param on_done? fun(ok: boolean, result: string|nil) result is the new
  ---   container id on success, raw error output otherwise
  function M.run_container(opts, on_done)
    local cmd = { bin, "run", "-d" }

    if opts.name and opts.name ~= "" then
      vim.list_extend(cmd, { "--name", opts.name })
    end
    for _, p in ipairs(opts.ports or {}) do
      vim.list_extend(cmd, { "-p", p })
    end
    for _, v in ipairs(opts.volumes or {}) do
      vim.list_extend(cmd, { "-v", v })
    end
    for _, e in ipairs(opts.env or {}) do
      vim.list_extend(cmd, { "-e", e })
    end
    cmd[#cmd + 1] = opts.image
    vim.list_extend(cmd, opts.command or {})

    local stdout_lines = {}
    local stderr_lines = {}

    local job_id = require("sandbox.util.start_text").jobstart(require("sandbox.util.start_argv")(cmd), {
      stdout_buffered = true,
      stderr_buffered = true,
      on_stdout = function(_, data)
        if data then
          vim.list_extend(stdout_lines, data)
        end
      end,
      on_stderr = function(_, data)
        if data then
          vim.list_extend(stderr_lines, data)
        end
      end,
      on_exit = function(_, code, _)
        vim.schedule(function()
          if not on_done then
            return
          end
          if code == 0 then
            local id = table.concat(stdout_lines, ""):gsub("%s+", "")
            on_done(true, id ~= "" and id or nil)
          else
            on_done(false, table.concat(stderr_lines, "\n"))
          end
        end)
      end,
    })

    -- `jobstart` returning <= 0 means `on_exit` never fires (0: invalid
    -- arguments, -1: cmd[1] not executable) -- report it the same way a
    -- failed run would, instead of returning as if one had started.
    if job_id <= 0 and on_done then
      vim.schedule(function()
        on_done(false, "Failed to start " .. cmd[1] .. " (jobstart returned " .. job_id .. ")")
      end)
    end
  end

  return M
end

return Shared
