--- The answers of a list command arrive later than the question. What a late one may do to the screen: a timed
--- refresh leaves the focus and a closed list alone, and an overtaken answer does not replace a newer one.
---
--- Real commands, real views, a fake engine that keeps every callback until the case answers it.
---@diagnostic disable: need-check-nil

local ui_reset = require("TESTS.sandbox.helpers.ui_reset")

---@type table<string, fun(...)[]>
local asked
local notices
local active

--- @param name any
--- @return boolean
local function is_plugin_module(name)
  return type(name) == "string" and (name == "sandbox" or name:find("^sandbox%.") ~= nil)
end

local function forget()
  for name in pairs(package.loaded) do
    if is_plugin_module(name) then
      package.loaded[name] = nil
    end
  end
end

--- @param interval integer|nil
local function install(interval)
  forget()
  asked, notices, active = {}, {}, "docker"
  local config = require("sandbox.config")
  config.options.refresh_interval = interval
  config.options.confirm_destructive = false
  local function note(msg)
    notices[#notices + 1] = msg
  end
  package.loaded["sandbox.notify"] = { info = note, warn = note, error = note }
  package.loaded["sandbox"] = {
    resolve_engine_name = function()
      return active
    end,
    get_engine = function()
      return setmetatable({}, {
        __index = function(_, method)
          return function(...)
            asked[method] = asked[method] or {}
            for i = 1, select("#", ...) do
              local arg = select(i, ...)
              if type(arg) == "function" then
                asked[method][#asked[method] + 1] = arg
                return
              end
            end
          end
        end,
      })
    end,
  }
end

--- @param names string[]
--- @return table[]
local function containers(names)
  return vim.tbl_map(function(name)
    return { id = "id-" .. name, name = name, status = "running", image = "alpine" }
  end, names)
end

--- @return string[]
local function shown()
  local names = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if require("TESTS.sandbox.helpers.buf_name").of(buf) == "sandbox.nvim://container-list" then
      for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        names[#names + 1] = line:match("%] (%S+) ")
      end
    end
  end
  return names
end

local function questions()
  return asked.list_containers and #asked.list_containers or 0
end

--- @param n integer
local function wait_for_question(n)
  vim.wait(5000, function()
    return questions() >= n
  end, 5)
  assert.is_true(questions() >= n, "the timer asked again")
end

describe("the answer of a list command", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  it("of a timed refresh leaves the focus where the user works", function()
    install(20)
    local work = vim.api.nvim_get_current_win()
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "web" }))
    local list = vim.api.nvim_get_current_win()
    assert.are_not.equal(work, list, "the list the user asked for gets the focus")

    vim.api.nvim_set_current_win(work)
    wait_for_question(2)
    asked.list_containers[2](containers({ "web", "db" }))

    assert.are.same({ "web", "db" }, shown())
    assert.are.equal(work, vim.api.nvim_get_current_win())
  end)

  it("of a timed refresh does not reopen a list closed in the meantime", function()
    install(20)
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "web" }))
    wait_for_question(2)
    vim.api.nvim_win_close(vim.api.nvim_get_current_win(), true)
    local windows = #vim.api.nvim_list_wins()

    asked.list_containers[2](containers({ "web" }))

    assert.are.equal(windows, #vim.api.nvim_list_wins())
  end)

  it("is waited for before the timer asks again", function()
    install(10)
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "web" }))
    wait_for_question(2)
    vim.wait(300)
    assert.are.equal(2, questions(), "one process at a time on an engine that hangs")

    asked.list_containers[2](containers({ "web" }))
    wait_for_question(3)
  end)

  it("is dropped when a later question was answered first", function()
    install()
    local list = require("sandbox.bindings.usrcmds.container_commands").list
    list()
    list()
    asked.list_containers[2](containers({ "new" }))
    asked.list_containers[1](containers({ "old" }))

    assert.are.same({ "new" }, shown())
  end)
end)
