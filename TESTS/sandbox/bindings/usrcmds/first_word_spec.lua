-- A destination typed with a space must not be cut to its first word.
--
-- `:Sbx image save <image> my backup.tar` must either write "my backup.tar" or be refused; it must never write "my".
-- Driven through the real `:Sbx` command with every command module it reaches replaced by a recorder: no engine and
-- no wsl.exe is started, nothing is written.

local STUBBED = {
  "sandbox",
  "sandbox.bindings.usrcmds",
  "sandbox.bindings.usrcmds.image_commands",
  "sandbox.bindings.usrcmds.wsl_commands",
  "sandbox.bindings.usrcmds.container_commands",
  "sandbox.bindings.usrcmds.compose_commands",
}

describe("bindings.usrcmds: a destination with a space", function()
  local calls
  local saved

  ---@param op string
  local function record(op)
    return function(a, b)
      calls[#calls + 1] = op .. "|" .. tostring(a) .. "|" .. tostring(b)
    end
  end

  ---A command module stub: the recorder under test, every other function does nothing.
  ---@param fns table<string, function>
  local function module(fns)
    return setmetatable(fns, {
      __index = function()
        return function() end
      end,
    })
  end

  ---@param cmd string
  ---@return string
  local function run(cmd)
    calls = {}
    -- A refusal may surface as an error of the command; the recorded calls are the verdict.
    pcall(vim.api.nvim_command, cmd)
    return table.concat(calls, " ; ")
  end

  before_each(function()
    saved = {}
    for _, name in ipairs(STUBBED) do
      saved[name] = package.loaded[name]
    end
    package.loaded["sandbox"] = {
      get_engine = function()
        return "docker"
      end,
      when_engine_known = function(cb)
        cb()
      end,
    }
    package.loaded["sandbox.bindings.usrcmds.image_commands"] = module({ save = record("save") })
    package.loaded["sandbox.bindings.usrcmds.container_commands"] =
      module({ cp = record("cp"), remove = record("remove"), exec_once = record("exec_once") })
    package.loaded["sandbox.bindings.usrcmds.compose_commands"] = module({ down = record("down") })
    package.loaded["sandbox.bindings.usrcmds.wsl_commands"] = module({
      import = record("import"),
      export = record("export"),
      available = function()
        return true
      end,
    })
    package.loaded["sandbox.bindings.usrcmds"] = nil
    require("sandbox.bindings.usrcmds").setup()
  end)

  after_each(function()
    for _, name in ipairs(STUBBED) do
      package.loaded[name] = saved[name]
    end
    pcall(vim.api.nvim_del_user_command, "Sandbox")
    pcall(vim.api.nvim_del_user_command, "Sbx")
  end)

  local routes = {
    { label = "image save", cmd = "Sbx image save img %s", call = "save|img|%s" },
    { label = "wsl export", cmd = "Sbx wsl export distro %s", call = "export|distro|%s" },
    { label = "container cp", cmd = "Sbx container cp box:/f %s", call = "cp|box:/f|%s" },
  }

  it("surplus words are refused and nothing runs", function()
    assert.are.equal("remove|a|nil", run("Sbx container remove a"))
    assert.are.equal("", run("Sbx container remove a b"))
    assert.are.equal("", run("Sbx! compose down other"))
    assert.are.equal("", run("Sbx container cp my file box:/f"))
    -- the words of an exec are its command, not surplus
    assert.are.equal(1, select(2, run("Sbx container exec-once box ls -a"):gsub("exec_once", "")))
  end)

  -- The wording is lib.nvim's (a newer one shows the whole call), so only the advice to quote is asked for.
  it("a refusal says how to write a path with blanks", function()
    local notes = {}
    local notify = vim.notify
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      notes[#notes + 1] = tostring(msg)
    end
    local ok, err = pcall(function()
      for _, cmd in ipairs({ "Sbx container cp my file box:/f", "Sbx wsl import deb C:/my dir x.tar" }) do
        notes = {}
        assert.are.equal("", run(cmd))
        vim.wait(20)
        local text = table.concat(notes, "\n")
        assert(
          text:lower():find("quote", 1, true) or text:find('"', 1, true),
          ("%s: no advice in %q"):format(cmd, text)
        )
      end
    end)
    vim.notify = notify
    assert(ok, err)
  end)

  for _, route in ipairs(routes) do
    it(route.label .. ": one word, an escaped space and quotes arrive whole (control)", function()
      assert.are.equal(route.call:format("backup"), run(route.cmd:format("backup")))
      assert.are.equal(route.call:format("my backup"), run(route.cmd:format("my\\ backup")))
      assert.are.equal(route.call:format("my backup"), run(route.cmd:format('"my backup"')))
    end)

    it(route.label .. ": two words are one destination or nothing at all", function()
      local got = run(route.cmd:format("my backup"))
      -- asserted in both cases: a refusal starts nothing
      assert.is_true(got == "" or got == route.call:format("my backup"), got)
    end)
  end
end)
