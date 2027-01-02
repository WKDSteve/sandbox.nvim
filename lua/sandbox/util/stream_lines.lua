---@module 'sandbox.util.stream_lines'
--- Run a command and hand its output over line by line while it runs -- the counterpart of
--- `run_argv.run_async_captured`, which delivers everything at the end.
---
--- stdout and stderr are two independent byte streams; `vim.system` invokes their callbacks separately
--- as each pipe has data, in whatever order the OS delivers them. A single shared buffer would splice a
--- stdout chunk that has not seen its newline yet with an unrelated stderr chunk that arrives first --
--- e.g. stdout emits "foo" (no newline), then stderr emits "bar\n": a shared buffer turns that into one
--- line "foobar" that never existed in either stream. Each stream gets its own collector, so a line is
--- only ever completed by more of the *same* stream.

-- The same completed env `run_argv` uses (PATH and session variables a non-login start lacks); an
-- optional, newer lib.nvim submodule (LUA-05).
local ok_env, spawn_env = pcall(require, "lib.nvim.cross.run.env")

--- @class Sandbox.StreamHandle
--- @field stop fun() end the process (once; harmless after it has exited)

local exit_code = require("sandbox.util.exit_code")

--- @param argv string[]
--- @param on_lines fun(lines: string[], stream: "stdout"|"stderr") on the main loop, one call per chunk
--- @param on_exit fun(code: integer|nil, spawn_error: string|nil) on the main loop, after the last line;
---        `code` is nil when the process never started
--- @return Sandbox.StreamHandle
return function(argv, on_lines, on_exit)
  local collectors = {
    stdout = require("lib.nvim.system.lines").collector(),
    stderr = require("lib.nvim.system.lines").collector(),
  }

  ---@param stream "stdout"|"stderr"
  local function reader(stream)
    return function(_, data)
      if not data then
        return
      end
      local lines = collectors[stream].feed(data)
      if #lines > 0 then
        vim.schedule(function()
          on_lines(lines, stream)
        end)
      end
    end
  end

  local spawn_opts = { stdout = reader("stdout"), stderr = reader("stderr") }
  if ok_env then
    spawn_opts = spawn_env.apply(spawn_opts)
  end

  local over = false -- exited, or told to
  local spawn_ok, job = pcall(vim.system, require("sandbox.util.start_argv")(argv), spawn_opts, function(obj)
    over = true
    local rest = { stdout = collectors.stdout.flush(), stderr = collectors.stderr.flush() }
    vim.schedule(function()
      for _, stream in ipairs({ "stdout", "stderr" }) do
        if rest[stream] then
          on_lines({ rest[stream] }, stream)
        end
      end
      on_exit(exit_code(obj))
    end)
  end)

  if not spawn_ok then
    -- `vim.system` throws synchronously (uv.spawn ENOENT and friends) instead of reporting a failed
    -- spawn through the exit callback -- without this, the caller's `handle` assignment never
    -- completes, so it never binds `q` or the kill-handler on the buffer it already opened.
    vim.schedule(function()
      on_exit(nil, require("sandbox.util.start_text").text(job))
    end)
    return { stop = function() end }
  end

  job = job --[[@as vim.SystemObj]]
  return {
    stop = function()
      if not over then
        over = true
        job:kill("sigterm")
      end
    end,
  }
end
