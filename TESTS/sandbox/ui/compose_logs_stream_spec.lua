-- `:Sandbox compose logs` / `logs-follow` fill their buffer while the CLI runs. Real command, adapter
-- and view; `vim.system` is replaced, the chunks are fed by hand.
---@diagnostic disable: need-check-nil

-- argv as the plugin names it, not the full path it starts: that is planted_program_spec.lua's business
package.loaded["sandbox.util.start_argv"] = nil
package.preload["sandbox.util.start_argv"] = function()
  return function(argv)
    return argv
  end
end

local ui_reset = require("TESTS.sandbox.helpers.ui_reset")

local NAME = "sandbox.nvim://logs/compose-logs"

-- The plain buffer of lines, which a lib.nvim without the reading copy gets; with it: `log_reader_spec.lua`.
describe("compose logs stream into their buffer", function()
  local real_system
  local spawned, notices, spawn_error

  local function forget()
    for name in pairs(package.loaded) do
      if name == "sandbox" or name:sub(1, 8) == "sandbox." then
        package.loaded[name] = nil
      end
    end
  end

  before_each(function()
    spawned, notices, spawn_error = {}, {}, nil
    real_system = vim.system
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(cmd, opts, on_exit)
      if spawn_error then
        error(spawn_error, 0)
      end
      local proc = { cmd = cmd, opts = opts, on_exit = on_exit, kills = 0 }
      spawned[#spawned + 1] = proc
      ---@diagnostic disable-next-line: return-type-mismatch
      return {
        kill = function()
          proc.kills = proc.kills + 1
        end,
      }
    end
    forget()
    package.loaded["sandbox.ui.log_reader"] = {
      available = function()
        return false
      end,
    }
    local function record(level)
      return function(msg)
        notices[#notices + 1] = level .. ": " .. msg
      end
    end
    package.loaded["sandbox.notify"] = { info = record("info"), warn = record("warn"), error = record("error") }
    package.loaded["sandbox.util.compose_file"] = {
      listed = function() end,
      find = function()
        return "/proj/compose.yml"
      end,
    }
    package.loaded["sandbox"] = {
      get_compose_engine = function()
        return require("sandbox.adapters.docker.compose_engine")
      end,
    }
  end)

  after_each(function()
    local buf = vim.fn.bufnr(NAME)
    if buf > 0 then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.system = real_system
    forget()
    ui_reset.restore()
  end)

  ---@return string[]
  local function shown()
    return vim.api.nvim_buf_get_lines(vim.fn.bufnr(NAME), 0, -1, false)
  end

  --- Let everything scheduled so far run.
  local function flush()
    local done = false
    vim.schedule(function()
      done = true
    end)
    vim.wait(1000, function()
      return done
    end, 1)
  end

  ---@param i integer
  ---@param stream "stdout"|"stderr"
  ---@param data string
  local function feed(i, stream, data)
    spawned[i].opts[stream](nil, data)
    flush()
  end

  local function exit(i, code)
    spawned[i].on_exit({ code = code })
    flush()
  end

  local function commands()
    return require("sandbox.bindings.usrcmds.compose_commands")
  end

  it("opens at once and shows the lines while the process still runs", function()
    commands().logs()
    assert.are.same({ "docker", "compose", "-f", "/proj/compose.yml", "logs" }, spawned[1].cmd)
    assert.are.same({ "-- reading compose logs, press q to stop --" }, shown())

    feed(1, "stdout", "web | one\r\nweb | tw")
    assert.are.same({ "web | one" }, shown())
    feed(1, "stdout", "o\n")
    assert.are.same({ "web | one", "web | two" }, shown())
    assert.is_false(vim.bo[vim.fn.bufnr(NAME)].modifiable)

    feed(1, "stdout", "web | no newline")
    exit(1, 0)
    assert.are.same({ "web | one", "web | two", "web | no newline", "-- end of logs --" }, shown())
    assert.are.same({}, notices)
  end)

  it("keeps stderr apart: a warning neither joins a line nor shows up", function()
    commands().logs()
    feed(1, "stdout", "web | half")
    feed(1, "stderr", "warning: obsolete\n")
    feed(1, "stdout", " line\n")
    exit(1, 0)
    assert.are.same({ "web | half line", "-- end of logs --" }, shown())
    assert.are.same({}, notices)
  end)

  it("reports a failure with the CLI's stderr and closes the buffer's text with the exit code", function()
    commands().logs()
    feed(1, "stderr", "no such service\n")
    exit(1, 1)
    assert.are.same({ "error: Failed to get compose logs: no such service" }, notices)
    assert.are.same({ "-- process exited (1) --" }, shown())
  end)

  it("reports a CLI that does not start", function()
    spawn_error = "ENOENT: no such file or directory"
    commands().logs()
    flush()
    assert.are.equal(1, #notices)
    assert.is_truthy(notices[1]:find("ENOENT", 1, true), notices[1])
  end)

  for _, how in ipairs({ "normal q", "bdelete", "bwipeout" }) do
    it(how .. " stops the process, and its exit is no error", function()
      commands().logs()
      feed(1, "stdout", "web | one\n")
      vim.cmd(how)
      assert.are.equal(1, spawned[1].kills)
      feed(1, "stdout", "too late\n")
      exit(1, 143)
      assert.are.same({}, notices)
    end)
  end

  it("does not kill a process that has ended", function()
    commands().logs()
    exit(1, 0)
    vim.cmd("normal q")
    assert.are.equal(0, spawned[1].kills)
  end)

  it("a second run takes the buffer over: the first is stopped and its lines are dropped", function()
    commands().logs()
    commands().logs()
    assert.are.equal(1, spawned[1].kills)
    feed(1, "stdout", "from the first\n")
    feed(2, "stdout", "from the second\n")
    exit(1, 143)
    assert.are.same({ "from the second" }, shown())
    assert.are.same({}, notices)
    vim.cmd("normal q")
    assert.are.equal(1, spawned[2].kills)
  end)

  it("logs-follow passes -f and keeps its header", function()
    commands().logs_follow()
    assert.are.equal("-f", spawned[1].cmd[#spawned[1].cmd])
    assert.are.equal("logs", spawned[1].cmd[#spawned[1].cmd - 1])
    feed(1, "stdout", "web | one\n")
    assert.are.same({ "-- following compose logs, press q to stop --", "web | one" }, shown())
  end)

  it("follows the tail, but leaves a reader who scrolled up alone", function()
    commands().logs()
    feed(1, "stdout", "1\n2\n3\n")
    assert.are.equal(3, vim.api.nvim_win_get_cursor(0)[1])
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    feed(1, "stdout", "4\n")
    assert.are.equal(1, vim.api.nvim_win_get_cursor(0)[1])
  end)
end)
