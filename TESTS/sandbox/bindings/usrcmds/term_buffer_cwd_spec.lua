-- A session buffer is found again after `:cd`.
--
-- The buffers were named `sandbox.nvim://...`. Neovim 0.11 does not take a scheme with a dot for a URL: it made a
-- file name of it, with the current directory in front. After a `:cd` the next `--buffer` call did not find the
-- buffer of the call before and opened a second one, and a second `exec` did not count the session that was open.
-- `sandbox://` is a URL for every supported version, so the name stays as it was given.
--
-- The names are compared as Neovim gives them, without the helper that cuts a directory off.

local ui_reset = require("TESTS.sandbox.helpers.ui_reset")

--- Every buffer name that holds `part`.
---@param part string
---@return string[]
local function names_with(part)
  local out = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name:find(part, 1, true) then
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

describe("session buffers across a :cd", function()
  local real_jobstart, real_termopen, real_feedkeys, real_resolve
  local cwd, dirs

  before_each(function()
    real_jobstart, real_termopen, real_feedkeys = vim.fn.jobstart, vim.fn.termopen, vim.api.nvim_feedkeys
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.jobstart = function()
      return 1
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.termopen = function()
      return 1
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.api.nvim_feedkeys = function() end
    local sandbox = require("sandbox")
    real_resolve = sandbox.resolve_engine_name
    ---@diagnostic disable-next-line: duplicate-set-field
    sandbox.resolve_engine_name = function()
      return "docker"
    end
    cwd = vim.fn.getcwd()
    dirs = {}
    for i = 1, 2 do
      dirs[i] = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(dirs[i], "p")
    end
    vim.cmd.cd(vim.fn.fnameescape(dirs[1]))
  end)

  after_each(function()
    vim.fn.jobstart, vim.fn.termopen, vim.api.nvim_feedkeys = real_jobstart, real_termopen, real_feedkeys
    require("sandbox").resolve_engine_name = real_resolve
    ui_reset.restore()
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    for _, dir in ipairs(dirs) do
      vim.fn.delete(dir, "d")
    end
  end)

  it("replaces the terminal buffer of the same command instead of adding one", function()
    local commands = require("sandbox.bindings.usrcmds.container_commands_buffer")
    commands.start("abc123")
    -- the first one stays shown, so it is still there when the second call looks for it
    vim.cmd.cd(vim.fn.fnameescape(dirs[2]))
    commands.start("abc123")

    assert.are.same({ "sandbox://term/start/abc123" }, names_with("term/start/abc123"))
  end)

  it("counts an open exec session made in another directory", function()
    local M = require("sandbox.adapters.docker.containers.exec_in_container")
    M.exec_in_container("web", { "sh" })
    vim.cmd.cd(vim.fn.fnameescape(dirs[2]))
    M.exec_in_container("web", { "sh" })

    assert.are.same({ "sandbox://exec/web", "sandbox://exec/web (2)" }, names_with("exec/web"))
  end)

  it("names the reading copy of a log the same way", function()
    local buf = require("sandbox.ui.log_reader").snapshot("web", { "one" })

    assert.are.equal("sandbox://logs/web", vim.api.nvim_buf_get_name(buf))
  end)
end)
