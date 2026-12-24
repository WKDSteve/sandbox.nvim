--- Unlike the adapter specs (which fake this module out), these exercise
--- util/run_argv.lua itself against a real, trivial, always-available
--- command -- there's no docker/podman dependency to fake here, this *is*
--- the shell-out primitive.

describe("util.run_argv", function()
  local run_argv = require("sandbox.util.run_argv")
  local echo_cmd = vim.fn.has("win32") == 1 and { "cmd", "/c", "echo hello" } or { "echo", "hello" }

  it("run_blocking_captured returns ok=true and captures stdout", function()
    local ok, output = run_argv.run_blocking_captured(echo_cmd)

    assert.is_true(ok)
    assert.is_not_nil(output:find("hello", 1, true))
  end)

  it("run_blocking_captured fails (returns ok=false, or raises) for a nonexistent binary", function()
    -- lib.nvim's vim.system-backed path currently raises ENOENT here rather
    -- than returning ok=false (a gap worth fixing upstream in lib.nvim,
    -- separate from this plugin); accept either outcome so this test
    -- documents the real behavior instead of asserting a false guarantee.
    local pcall_ok, ok = pcall(run_argv.run_blocking_captured, { "sandbox-nvim-definitely-not-a-real-binary" })

    assert.is_true(not pcall_ok or ok == false)
  end)

  it("run_async_captured does not block and eventually calls on_done", function()
    local done_ok, done_output
    local handle = run_argv.run_async_captured(echo_cmd, function(ok, output)
      done_ok, done_output = ok, output
    end)

    assert.is_function(handle.stop)
    -- on_done hasn't necessarily fired synchronously -- give the event loop a turn.
    vim.wait(2000, function()
      return done_ok ~= nil
    end, 10)

    assert.is_true(done_ok)
    assert.is_not_nil(done_output:find("hello", 1, true))
  end)

  -- ERR-01: `vim.system` throws synchronously (uv.spawn ENOENT and friends)
  -- instead of reporting a failed spawn through its exit callback. Unguarded,
  -- that would skip `on_done` entirely and leave any progress indicator
  -- started above it stuck in the statusline for the rest of the session.
  it("run_async_captured reports a failed spawn through on_done instead of throwing", function()
    local done_ok, done_output
    local handle
    local ok = pcall(function()
      handle = run_argv.run_async_captured({ "sandbox-nvim-definitely-not-a-real-binary" }, function(ok_, output)
        done_ok, done_output = ok_, output
      end)
    end)

    assert.is_true(ok, "must not throw synchronously")
    assert.is_not_nil(handle)
    assert.is_function(handle.stop)

    vim.wait(2000, function()
      return done_ok ~= nil
    end, 10)

    assert.is_false(done_ok)
    assert.is_not_nil(done_output)
    assert.has_no.errors(function()
      handle.stop()
    end)
  end)

  --- Both paths have to hand callers the same bytes, or an adapter that
  --- parses the output gets different data depending on whether its caller
  --- passed `on_done`. The blocking path gets LF endings from `vim.system`'s
  --- `text = true`; the async path collects through a function handler, which
  --- `text` does not cover, so it normalizes the joined output itself.
  ---
  --- Driven with an explicit CRLF payload rather than relying on the host
  --- being Windows, so the case is exercised on every platform.
  it("run_async_captured normalizes CRLF, like the blocking path", function()
    local crlf_cmd = vim.fn.has("win32") == 1 and { "cmd", "/c", "echo one& echo two" }
      or { "printf", "one\r\ntwo\r\n" }

    local done_output
    run_argv.run_async_captured(crlf_cmd, function(_, output)
      done_output = output
    end)
    vim.wait(2000, function()
      return done_output ~= nil
    end, 10)

    assert.is_not_nil(done_output)
    assert.is_nil(done_output:find("\r\n", 1, true))
    assert.are.same({ "one", "two" }, vim.split(vim.trim(done_output), "\n", { plain = true }))
  end)

  --- lib.nvim (a hard dependency of the suite) provides the progress
  --- indicator; a checkout without it is a broken test setup, not a skip. The
  --- "statusline" style is what makes this testable at all: it is headless and
  --- keeps its text in a readable registry, so there is no window or
  --- notification to intercept.
  describe("progress indicator", function()
    local statusline = require("lib.nvim.progress.styles.statusline")
    local config = require("sandbox.config")
    local prev_style

    before_each(function()
      prev_style = config.options.progress_style
      config.options.progress_style = "statusline"
    end)

    after_each(function()
      config.options.progress_style = prev_style
    end)

    it("publishes the operation while it runs and clears it afterwards", function()
      -- Long enough to outlive the 150ms delay guard, so the handle actually
      -- becomes visible rather than being suppressed as a fast operation.
      local sleep_cmd = vim.fn.has("win32") == 1 and { "cmd", "/c", "ping -n 2 127.0.0.1 >NUL" } or { "sleep", "1" }

      local finished = false
      run_argv.run_async_captured(sleep_cmd, function()
        finished = true
      end)

      vim.wait(1000, function()
        return #statusline.active() > 0
      end, 10)
      local active = statusline.active()
      assert.is_true(#active > 0)
      assert.is_not_nil(active[1]:find("sandbox.nvim", 1, true))

      vim.wait(5000, function()
        return finished
      end, 10)
      -- finish() runs in the same tick as on_done, so the registry is already
      -- drained by the time the callback has fired.
      assert.equals(0, #statusline.active())
    end)

    it("does not leave a stale entry behind when the job is stopped", function()
      local sleep_cmd = vim.fn.has("win32") == 1 and { "cmd", "/c", "ping -n 5 127.0.0.1 >NUL" } or { "sleep", "5" }

      local finished = false
      local handle = run_argv.run_async_captured(sleep_cmd, function()
        finished = true
      end)

      vim.wait(1000, function()
        return #statusline.active() > 0
      end, 10)
      handle.stop()

      vim.wait(5000, function()
        return finished
      end, 10)
      assert.is_true(finished)
      assert.equals(0, #statusline.active())
    end)
  end)

  -- libuv: code 0 plus the signal. The output so far is there, so only the signal tells it from success.
  describe("a process ended by a signal @spawn", function()
    if vim.fn.has("win32") == 1 then
      return
    end
    local argv = { "sh", "-c", "echo half; kill -9 $$" }

    it("is a failure for the blocking runner", function()
      local ok, out = run_argv.run_blocking_captured(argv)
      assert.is_false(ok)
      assert.equals("half\n", out)
    end)

    it("is a failure with code 128 + signal for the async runner", function()
      local got
      run_argv.run_async_captured(argv, function(ok, _, code)
        got = { ok, code }
      end, { progress = false })
      vim.wait(5000, function()
        return got ~= nil
      end, 10)
      assert.same({ false, 137 }, got)
    end)

    it("does not end a stream with exit code 0", function()
      local got
      require("sandbox.util.stream_lines")(argv, function() end, function(code)
        got = code
      end)
      vim.wait(5000, function()
        return got ~= nil
      end, 10)
      assert.equals(137, got)
    end)
  end)
end)

describe("util.run_argv: the label of the progress indicator", function()
  it("cuts a long subject between two characters", function()
    local saved = { progress = package.loaded["lib.nvim.progress"], run = package.loaded["sandbox.util.run_argv"] }
    local real_system = vim.system
    local text
    package.loaded["lib.nvim.progress"] = {
      create = function()
        return {
          update = function(_, opts)
            text = opts.text
          end,
          on_cancel = function() end,
        }
      end,
    }
    package.loaded["sandbox.util.run_argv"] = nil
    vim.system = function()
      return { kill = function() end }
    end
    local ok, err = pcall(function()
      require("sandbox.util.run_argv").run_async_captured({ "docker", "cp", string.rep("ä", 30) }, function() end)
    end)
    vim.system = real_system
    package.loaded["lib.nvim.progress"], package.loaded["sandbox.util.run_argv"] = saved.progress, saved.run
    assert(ok, err)

    assert.are.equal("docker cp " .. string.rep("ä", 19) .. "…", text)
  end)
end)
