-- Container logs in the reading copy of lib.nvim (`sandbox.ui.log_reader` behind `sandbox.ui.log_stream_view`).
--
-- The reading copy is real here; the process is a double that records whether it was stopped. What the plain
-- buffer of lines guaranteed must still hold: every way out of the buffer stops the process, a second run of the
-- same log takes the buffer over, late lines of a stopped run are dropped. New: entries with levels, no colour
-- codes in the buffer, a limit.
---@diagnostic disable: need-check-nil

local ui_reset = require("TESTS.sandbox.helpers.ui_reset")
local buf_name = require("TESTS.sandbox.helpers.buf_name")

if not pcall(require, "lib.nvim.logview") then
  describe("container logs in the reading copy", function()
    it("needs a lib.nvim with lib.nvim.logview", function()
      print("n/a  this lib.nvim has no lib.nvim.logview")
    end)
  end)
  return
end

describe("container logs in the reading copy", function()
  local function forget()
    for name in pairs(package.loaded) do
      if name == "sandbox" or name:sub(1, 8) == "sandbox." then
        package.loaded[name] = nil
      end
    end
  end

  before_each(forget)
  after_each(function()
    forget()
    ui_reset.restore()
  end)

  ---@param name string
  ---@return integer|nil
  local function buffer_named(name)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if buf_name.of(buf) == name then
        return buf
      end
    end
  end

  --- The rows of the reading copy without its header row, each without its number column.
  ---@param buf integer
  ---@return string[]
  local function rows(buf)
    local out = {}
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
      if i > 1 then
        out[#out + 1] = line
      end
    end
    return out
  end

  ---@param buf integer
  ---@param text string
  ---@return boolean
  local function shows(buf, text)
    for _, line in ipairs(rows(buf)) do
      if line:find(text, 1, true) then
        return true
      end
    end
    return false
  end

  --- A run: `start` of the view gets a handle that counts its stops; the test feeds it.
  ---@param name string
  ---@return table r # `buf`, `stopped` (a count), `append(lines)`, `finish(last?)`, `show(text)`
  local function run(name)
    local r = { stopped = 0 }
    r.buf = require("sandbox.ui.log_stream_view").open(name, { header = "-- header --" }, function(append, finish)
      r.append, r.finish = append, finish
      return {
        stop = function()
          r.stopped = r.stopped + 1
        end,
      }
    end)
    --- Wait until the batch of the view that carries `text` reached the buffer.
    ---@param text string
    function r.show(text)
      vim.wait(3000, function()
        return table.concat(vim.api.nvim_buf_get_lines(r.buf, 0, -1, false), "\n"):find(text, 1, true) ~= nil
      end, 10)
    end
    return r
  end

  it("is what the stream view opens with this lib.nvim", function()
    assert.is_true(require("sandbox.ui.log_reader").available())
    local r = run("abc123")
    assert.are.equal(r.buf, buffer_named("sandbox.nvim://logs/abc123"))
    assert.is_false(vim.bo[r.buf].modifiable)
    assert.are.equal(r.buf, vim.api.nvim_get_current_buf())
  end)

  it("shows the lines as entries while the process runs, without the plain header", function()
    local r = run("abc123")
    r.append({ "first", "second" })
    r.show("second")
    assert.is_true(shows(r.buf, "first"))
    assert.is_true(shows(r.buf, "second"))
    assert.is_false(shows(r.buf, "-- header --"))
    assert.are.equal(2, #rows(r.buf))
    assert.are.equal(0, r.stopped)
  end)

  it("shows a line that differs from the one before in a number only; gr folds them", function()
    local r = run("web")
    for i = 1, 3 do
      r.append({ "tick " .. i })
      r.show("tick " .. i)
    end
    assert.equals(3, #rows(r.buf))
    vim.api.nvim_feedkeys(vim.keycode("gr"), "xt", false)
    assert.equals(1, #rows(r.buf))
    assert.is_true(shows(r.buf, "×3"))
  end)

  it("takes colour codes out and reads the level of a line", function()
    local r = run("abc123")
    r.append({ "\27[32mweb-1  |\27[0m 2026-05-06T19:27:53.748123456Z listening on :8080" })
    r.append({ "\27[32mweb-1  |\27[0m 2026-05-06T19:27:54.000000000Z \27[31mERROR: connection refused\27[0m" })
    r.finish()
    local text = table.concat(vim.api.nvim_buf_get_lines(r.buf, 0, -1, false), "\n")
    assert.is_nil(text:find("\27", 1, true))
    assert.is_truthy(text:find("connection refused", 1, true))
    -- the docker format of lib.nvim read it: the header row names it, and the second entry is an error
    assert.is_truthy(vim.api.nvim_buf_get_lines(r.buf, 0, 1, false)[1]:find("docker", 1, true))
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.cmd("normal ]e")
    assert.is_truthy(vim.api.nvim_get_current_line():find("connection refused", 1, true))
  end)

  it("shows the last line of a run that ended, and stops nothing then", function()
    local r = run("abc123")
    r.append({ "one" })
    r.finish("-- process exited (1) --")
    assert.is_true(shows(r.buf, "one"))
    assert.is_true(shows(r.buf, "-- process exited (1) --"))
    vim.cmd("normal q")
    assert.are.equal(0, r.stopped)
    assert.is_false(vim.api.nvim_buf_is_valid(r.buf))
  end)

  for _, how in ipairs({ "normal q", "bdelete", "bwipeout" }) do
    it(how .. " stops the process, and lines that come after it are dropped", function()
      local r = run("abc123")
      r.append({ "one" })
      r.show("one")
      vim.cmd(how)
      assert.are.equal(1, r.stopped)
      assert.has_no.errors(function()
        r.append({ "too late" })
        r.finish("-- process exited (143) --")
      end)
      assert.are.equal(1, r.stopped)
    end)
  end

  it("q closes the window and lets the buffer go", function()
    local wins = #vim.api.nvim_list_wins()
    local r = run("abc123")
    assert.are.equal(wins + 1, #vim.api.nvim_list_wins())
    vim.cmd("normal q")
    assert.are.equal(wins, #vim.api.nvim_list_wins())
    assert.is_false(vim.api.nvim_buf_is_valid(r.buf))
  end)

  it("q in the only window of a tabpage shows the buffer of before again", function()
    vim.cmd("tabnew")
    local before = vim.api.nvim_get_current_buf()
    local r = run("abc123")
    vim.cmd("only")
    assert.are.equal(1, #vim.api.nvim_tabpage_list_wins(0))
    vim.cmd("normal q")
    assert.is_false(vim.api.nvim_buf_is_valid(r.buf))
    assert.are.equal(before, vim.api.nvim_get_current_buf())
  end)

  it("runs in the same buffer watch its unload once", function()
    local first = run("abc123")
    local second = run("abc123")
    local third = run("abc123")
    assert.are.equal(1, #vim.api.nvim_get_autocmds({ event = "BufUnload", buffer = third.buf, group = "sandbox_ui" }))
    vim.cmd("bdelete")
    assert.are.same({ 1, 1, 1 }, { first.stopped, second.stopped, third.stopped })
  end)

  it("a second run of the same log takes the buffer over: the first is stopped, its lines are dropped", function()
    local first = run("abc123")
    first.append({ "from the first" })
    first.show("from the first")
    local second = run("abc123")
    assert.are.equal(first.buf, second.buf)
    assert.are.equal(1, first.stopped)
    first.append({ "late line of the first" })
    second.append({ "from the second" })
    second.show("from the second")
    assert.is_true(shows(second.buf, "from the second"))
    assert.is_false(shows(second.buf, "from the first"))
    assert.is_false(shows(second.buf, "late line of the first"))
    assert.are.equal(0, second.stopped)
    vim.cmd("normal q")
    assert.are.equal(1, second.stopped)
    assert.are.equal(1, first.stopped)
  end)

  it("follows the tail, but leaves a reader who scrolled up alone", function()
    local r = run("abc123")
    r.append({ "server starts", "database is up", "listening" })
    r.show("listening")
    local last = vim.api.nvim_buf_line_count(r.buf)
    assert.are.equal(last, vim.api.nvim_win_get_cursor(0)[1])
    r.append({ "first request" })
    r.show("first request")
    assert.are.equal(last + 1, vim.api.nvim_win_get_cursor(0)[1])
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    r.append({ "client went away" })
    r.show("client went away")
    assert.are.equal(2, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("a log read in one piece is a finished reading copy under the container's name", function()
    require("sandbox.ui.log_stream_view").snapshot("abc123", { "starting", "ready" })
    local buf = buffer_named("sandbox.nvim://logs/abc123")
    assert.is_not_nil(buf)
    assert.are.equal(2, #rows(buf))
    assert.is_true(shows(buf, "starting") and shows(buf, "ready"))
    -- again: the same buffer, the new text
    require("sandbox.ui.log_stream_view").snapshot("abc123", { "second" })
    assert.are.equal(buf, buffer_named("sandbox.nvim://logs/abc123"))
    assert.are.equal(1, #rows(buf))
    assert.is_true(shows(buf, "second"))
  end)

  it("a snapshot takes the buffer of a run that still follows, and stops it", function()
    local r = run("abc123")
    r.append({ "live" })
    r.show("live")
    require("sandbox.ui.log_stream_view").snapshot("abc123", { "one", "two" })
    assert.are.equal(1, r.stopped)
    assert.is_false(shows(r.buf, "live"))
    assert.is_true(shows(r.buf, "one") and shows(r.buf, "two"))
  end)

  it("opens where the lists open, and closes with the key of keymaps.logs.close", function()
    -- A named engine: without one, setup() looks for it, and a machine with none gets an error message.
    require("sandbox.config").setup({ engine = "docker", list_split = "right", keymaps = { logs = { close = "Q" } } })
    local before = vim.api.nvim_get_current_win()
    local r = run("abc123")
    local win = vim.api.nvim_get_current_win()
    assert.are_not.equal(before, win)
    assert.is_true(vim.api.nvim_win_get_position(win)[2] > vim.api.nvim_win_get_position(before)[2])
    assert.are.equal("", vim.fn.maparg("q", "n"))
    vim.cmd("normal Q")
    assert.are.equal(1, r.stopped)
    assert.is_false(vim.api.nvim_buf_is_valid(r.buf))
  end)
end)
