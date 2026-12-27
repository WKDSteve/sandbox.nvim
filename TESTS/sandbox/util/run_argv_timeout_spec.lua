-- The limit of the synchronous path: a daemon that hangs (rather than refuses) must not hold the editor for
-- good. A fake `vim.system` stands in for the engine CLIs and records how long `wait` was asked to wait; nothing
-- real is started.
---@diagnostic disable: need-check-nil, duplicate-set-field

-- argv as the plugin names it, not the full path it starts: that is planted_program_spec.lua's business
package.loaded["sandbox.util.start_argv"] = nil
package.preload["sandbox.util.start_argv"] = function()
  return function(argv)
    return argv
  end
end

local HALF_AN_HOUR = 30 * 60 * 1000

describe("util.run_argv: time limits", function()
  local real_system
  local run_argv
  ---@type { cmd: string[], opts: table, limit?: integer }[]
  local calls
  --- What `wait` hands back.
  ---@type table|nil
  local result

  before_each(function()
    real_system = vim.system
    calls = {}
    result = { code = 0, signal = 0, stdout = "" }
    vim.system = function(cmd, opts, on_exit)
      -- lib.nvim's env module may start a shell of its own to complete the spawn environment
      if cmd[1] ~= "docker" and cmd[1] ~= "wsl" then
        return real_system(cmd, opts, on_exit)
      end
      local call = { cmd = cmd, opts = opts or {} }
      calls[#calls + 1] = call
      ---@diagnostic disable-next-line: return-type-mismatch
      return {
        wait = function(_, timeout)
          call.limit = timeout
          return result
        end,
        kill = function() end,
      }
    end
    package.preload["sandbox.util.run_argv"] = nil
    package.loaded["sandbox.util.run_argv"] = nil
    run_argv = require("sandbox.util.run_argv")
  end)

  after_each(function()
    vim.system = real_system
  end)

  it("the synchronous path waits no longer than 10 s", function()
    run_argv.run_blocking_captured({ "docker", "ps" })
    assert.are.equal(10000, calls[1].limit)
  end)

  it("keeps the limit the caller names", function()
    run_argv.run_blocking_captured({ "docker", "ps" }, nil, 500)
    assert.are.equal(500, calls[1].limit)
  end)

  it("reports a command stopped at the limit as a failure that says so", function()
    -- what `wait` returns for a process it killed at the limit
    result = { code = 124, signal = 9, stdout = "half a li" }
    local ok, out = run_argv.run_blocking_captured({ "docker", "ps", "-a" })
    assert.is_false(ok)
    assert.are.equal("docker ps: not finished within 10 s, stopped", out)
  end)

  it("survives a command whose pipes outlive the kill", function()
    result = nil
    local ok, out = run_argv.run_blocking_captured({ "docker", "ps" })
    assert.is_false(ok)
    assert.are.equal("docker ps: not finished within 10 s, stopped", out)
  end)

  it("hands the message to the adapter as its error", function()
    result = { code = 124, signal = 9, stdout = "" }
    local ok, err = run_argv.captured({ "docker", "rename", "a", "b" }, run_argv.ok_or_err)
    assert.is_false(ok)
    assert.are.equal("docker rename: not finished within 10 s, stopped", err)
  end)

  --- module, function, arguments, the limit its synchronous form gets
  local ADAPTERS = {
    { "sandbox.adapters.docker.containers.cp_container", "cp_container", { "a:/x", "y" }, HALF_AN_HOUR },
    { "sandbox.adapters.docker.images.load_image", "load_image", { "x.tar" }, HALF_AN_HOUR },
    { "sandbox.adapters.docker.images.save_image", "save_image", { "alpine", "x.tar" }, HALF_AN_HOUR },
    { "sandbox.adapters.wsl.export_distro", "export_distro", { "d", "x.tar" }, HALF_AN_HOUR },
    { "sandbox.adapters.wsl.import_distro", "import_distro", { "d", "dir", "x.tar" }, HALF_AN_HOUR },
    { "sandbox.adapters.wsl.set_version_distro", "set_version_distro", { "d", 2 }, HALF_AN_HOUR },
    { "sandbox.adapters.wsl.start_distro", "start_distro", { "d" }, 60000 },
    { "sandbox.adapters.docker.images.tag_image", "tag_image", { "a", "b" }, 10000 },
  }

  for _, case in ipairs(ADAPTERS) do
    local module, fn, args, limit = case[1], case[2], case[3], case[4]
    it(("%s without on_done waits up to %d s"):format(fn, limit / 1000), function()
      -- bound to the run_argv of this case
      package.loaded[module] = nil
      package.loaded[(module:gsub("%.docker%.", ".cli."))] = nil
      require(module)[fn](unpack(args))
      package.loaded[module] = nil
      assert.are.equal(limit, calls[1].limit)
    end)
  end

  it("the async path has a limit only when one is named", function()
    run_argv.run_async_captured({ "docker", "ps" }, function() end, { progress = false, timeout_ms = 1234 })
    run_argv.run_async_captured({ "docker", "pull", "x" }, function() end, { progress = false })
    run_argv.run_async_captured(
      { "docker", "cp", "a:/x", "y" },
      function() end,
      { progress = false, sync_timeout_ms = HALF_AN_HOUR }
    )
    assert.are.equal(1234, calls[1].opts.timeout)
    assert.is_nil(calls[2].opts.timeout)
    assert.is_nil(calls[3].opts.timeout)
  end)
end)
