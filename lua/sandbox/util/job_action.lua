---@module 'sandbox.util.job_action'
--- Run an engine command whose only answer is success or failure (`stop`, `kill`, `rm`, ...) as a job.
---
--- A failure carries what the CLI wrote to stderr -- "container is running", "volume is in use", "Cannot connect to
--- the Docker daemon" -- and only without any of it the bare exit code.

--- @param cmd string[]
--- @param on_done? fun(ok: boolean, err: string|nil)
return function(cmd, on_done)
  --- @param ok boolean
  --- @param err string|nil
  local function report(ok, err)
    if on_done then
      vim.schedule(function()
        on_done(ok, err)
      end)
    end
  end

  local stderr_lines = {}
  local started, job_id = pcall(vim.fn.jobstart, require("sandbox.util.start_argv")(cmd), {
    stderr_buffered = true,
    on_stderr = function(_, data)
      vim.list_extend(stderr_lines, data or {})
    end,
    on_exit = function(_, code)
      if code == 0 then
        report(true, nil)
        return
      end
      local err = vim.trim(table.concat(stderr_lines, "\n"))
      report(false, err ~= "" and err or ("exit code " .. code))
    end,
  })
  -- `on_exit` never runs for a job that did not start (0: invalid arguments, -1: cmd[1] is not executable).
  if not started or job_id <= 0 then
    report(false, started and ("failed to start " .. cmd[1]) or require("sandbox.util.start_text").text(job_id))
  end
end
