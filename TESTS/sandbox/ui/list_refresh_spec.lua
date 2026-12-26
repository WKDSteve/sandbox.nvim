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

describe("a list of one engine after the switch to another", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  --- @param keys string
  local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "x", false)
  end

  --- A list of docker's volumes on screen, podman active since.
  local function stale_volumes()
    install()
    require("sandbox.bindings.usrcmds.volume_commands").list()
    asked.list_volumes[1]({ { name = "data", driver = "local" }, { name = "cache", driver = "local" } })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
  end

  it("does not remove the volume of the same name in the other engine", function()
    stale_volumes()
    active = "podman"
    press("D")
    assert.is_nil(asked.remove_volume)
    assert.is_truthy(notices[#notices]:find("from docker, the active engine is podman", 1, true), notices[#notices])

    active = "docker"
    press("D")
    assert.are.equal(1, #asked.remove_volume)
  end)

  it("does not remove a selection either", function()
    stale_volumes()
    active = "podman"
    press("VjD")
    assert.is_nil(asked.remove_volume)

    active = "docker"
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    press("VjD")
    assert.are.equal(2, #asked.remove_volume)
  end)

  it("does not stop a selection of containers", function()
    install()
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "web", "db" }))
    active = "podman"
    press("ggVjx")
    assert.is_nil(asked.stop_container)
  end)

  it("drops the batch when the engine changed while the question was open", function()
    stale_volumes()
    local answer
    package.loaded["sandbox.util.confirm"] = {
      destructive = function(_, on_confirm)
        answer = on_confirm
      end,
    }
    press("VjD")
    package.loaded["sandbox.util.confirm"] = nil
    active = "podman"
    answer()
    assert.is_nil(asked.remove_volume)
  end)

  it("acts again once the list was read from the new engine", function()
    stale_volumes()
    active = "podman"
    require("sandbox.bindings.usrcmds.volume_commands").list()
    asked.list_volumes[2]({ { name = "data", driver = "local" } })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    press("D")
    assert.are.equal(1, #asked.remove_volume)
  end)

  it("shows podman's images in the same window once the timer asks the new engine", function()
    install(20)
    require("sandbox.bindings.usrcmds.image_commands").list()
    asked.list_images[1]({ { id = "i1", repository = "nginx", tag = "latest" } })
    local windows = #vim.api.nvim_list_wins()
    active = "podman"
    vim.wait(5000, function()
      return #asked.list_images >= 2
    end, 5)
    -- a question asked just before the switch may still be docker's
    asked.list_images[2]({ { id = "i1", repository = "nginx", tag = "latest" } })
    vim.wait(5000, function()
      return #asked.list_images >= 3
    end, 5)
    asked.list_images[3]({ { Id = "i1", Names = { "docker.io/library/redis:7" }, Size = 1 } })
    assert.are.equal(windows, #vim.api.nvim_list_wins())
    local rows = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
    assert.is_truthy(rows:find("redis", 1, true), rows)
    assert.is_nil(rows:find("nginx", 1, true))
  end)
end)

describe("the cursor of a list that is loaded again", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  --- @return string
  local function row()
    return (vim.api.nvim_get_current_line())
  end

  it("stays on its container when another one comes in above it", function()
    install()
    local list = require("sandbox.bindings.usrcmds.container_commands").list
    list()
    asked.list_containers[1](containers({ "db", "web" }))
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    list()
    asked.list_containers[2](containers({ "api", "db", "web" }))

    assert.is_truthy(row():find("web", 1, true), row())
  end)

  it("stays on its container when the ones above it are gone", function()
    install()
    local list = require("sandbox.bindings.usrcmds.container_commands").list
    list()
    asked.list_containers[1](containers({ "a", "b", "c", "d" }))
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    list()
    asked.list_containers[2](containers({ "c", "d" }))

    assert.is_truthy(row():find(" c ", 1, true), row())
  end)

  it("tells the tags of one image apart", function()
    install()
    local list = require("sandbox.bindings.usrcmds.image_commands").list
    local a, b = { id = "i1", repository = "app", tag = "a" }, { id = "i1", repository = "app", tag = "b" }
    list()
    asked.list_images[1]({ a, b })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    list()
    asked.list_images[2]({ { id = "i0", repository = "new", tag = "x" }, a, b })

    assert.is_truthy(row():find("app:b", 1, true), row())
  end)

  it("is not moved by the timer while rows are being selected", function()
    install(20)
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "db", "web" }))
    wait_for_question(2)
    vim.cmd("normal! ggVj")
    assert.are.equal("V", vim.api.nvim_get_mode().mode)
    asked.list_containers[2](containers({ "api", "db", "web" }))
    vim.cmd("normal! \27")

    assert.are.same({ "db", "web" }, shown())
    wait_for_question(3)
  end)
end)

describe("a list loaded again while a float has the focus", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  --- @return boolean
  local function in_float()
    return vim.api.nvim_win_get_config(0).relative ~= ""
  end

  --- @param keys string
  local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "x", false)
  end

  --- The list of a, b and c, reloaded with `key` pressed on b before the answer.
  --- @param key string
  local function reload_behind(key)
    install()
    require("sandbox.config").options.confirm_destructive = true
    local list = require("sandbox.bindings.usrcmds.container_commands").list
    list()
    asked.list_containers[1](containers({ "a", "b", "c" }))
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    list()
    press(key)
    assert.is_true(in_float(), "a float waits for an answer")
  end

  --- Answer the reload; a float that lost the focus closes on a later loop turn.
  --- @param names string[]
  local function answer(names)
    asked.list_containers[2](containers(names))
    vim.wait(100)
    assert.are.same(names, shown())
  end

  it("keeps the question, and a yes removes the container it named", function()
    reload_behind("D")
    local ids
    package.loaded["sandbox.core.usecases.containers.remove_container"] = function(_, id)
      ids = vim.list_extend(ids or {}, { id })
    end
    answer({ "new", "c", "a", "b" })

    assert.is_true(in_float(), "the question is still open")
    press("y")
    vim.wait(100)
    assert.are.same({ "id-b" }, ids)
    assert.are.equal("sandbox.nvim://container-list", require("TESTS.sandbox.helpers.buf_name").of(0))
  end)

  it("removes no neighbour when the container of the question is gone", function()
    reload_behind("D")
    local ids
    package.loaded["sandbox.core.usecases.containers.remove_container"] = function(_, id)
      ids = vim.list_extend(ids or {}, { id })
    end
    answer({ "a", "c" })

    assert.is_true(in_float(), "the question is still open")
    press("y")
    vim.wait(100)
    assert.are.same({ "id-b" }, ids)
  end)

  it("keeps the question when the list is not on screen yet", function()
    install()
    require("sandbox.config").options.confirm_destructive = true
    local cmds = require("sandbox.bindings.usrcmds.container_commands")
    cmds.list()
    cmds.prune()
    assert.is_true(in_float())
    asked.list_containers[1](containers({ "a" }))
    vim.wait(100)

    assert.are.same({ "a" }, shown())
    assert.is_true(in_float(), "the question is still open")
    press("<Esc>")
  end)
end)

describe("the filter of the container list", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  --- @param answer string
  local function filter_with(answer)
    package.loaded["ui.kit"] = setmetatable({
      input = function(opts)
        opts.on_submit(answer)
      end,
    }, { __index = require("ui.kit") })
    vim.api.nvim_feedkeys("f", "x", false)
    package.loaded["ui.kit"] = nil
  end

  it("survives a timed refresh, and a list loaded by hand is whole again", function()
    install(20)
    local list = require("sandbox.bindings.usrcmds.container_commands").list
    list()
    asked.list_containers[1](containers({ "db", "web" }))
    filter_with("WEB")
    assert.are.same({ "web" }, shown())

    wait_for_question(2)
    asked.list_containers[2](containers({ "db", "web", "web2" }))
    assert.are.same({ "web", "web2" }, shown())
    wait_for_question(3)
    asked.list_containers[3](containers({ "db", "web" }))
    assert.are.same({ "web" }, shown())

    filter_with("")
    assert.are.same({ "db", "web" }, shown())
    wait_for_question(4)
    asked.list_containers[4](containers({ "db", "web" }))
    assert.are.same({ "db", "web" }, shown())

    filter_with("web")
    list()
    asked.list_containers[#asked.list_containers](containers({ "db", "web" }))
    assert.are.same({ "db", "web" }, shown())
  end)
end)

describe("the question of a list's destructive key", function()
  after_each(function()
    ui_reset.restore()
    forget()
  end)

  --- The questions after `keys` on the last row (one list has a header).
  --- @param keys string
  --- @return string[]
  local function question_of(keys)
    local asked_for = {}
    package.loaded["sandbox.util.confirm"] = {
      destructive = function(prompt)
        asked_for[#asked_for + 1] = prompt
      end,
    }
    for _, name in ipairs({ "container_commands", "image_commands" }) do
      package.loaded["sandbox.bindings.usrcmds." .. name] = nil
    end
    return setmetatable(asked_for, {
      __call = function()
        vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
        vim.api.nvim_feedkeys(keys, "x", false)
        return asked_for
      end,
    })
  end

  it("names the container and its id", function()
    install()
    local questions_for = question_of("X")
    require("sandbox.bindings.usrcmds.container_commands").list()
    asked.list_containers[1](containers({ "web" }))
    assert.are.equal("Kill container web (id-web)?", questions_for()[1])
  end)

  it("names an image that lost its tag, one row or a selection, in both image lists", function()
    for engine, image in pairs({
      docker = { id = "0123abcd", repository = "nginx", tag = "<none>" },
      podman = { Id = "0123abcd", Names = { "nginx:<none>" }, Size = 1 },
    }) do
      for keys, want in pairs({
        D = "Remove image nginx:<none> (0123abcd)?",
        VD = "Remove 1 image?\n  nginx:<none> (0123abcd)",
      }) do
        install()
        active = engine
        local questions_for = question_of(keys)
        require("sandbox.bindings.usrcmds.image_commands").list()
        asked.list_images[1]({ image })
        assert.are.equal(want, questions_for()[1], engine .. " " .. keys)
      end
    end
  end)
end)
