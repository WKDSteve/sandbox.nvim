---@module 'sandbox.adapters.wsl.exec_in_distro'
---@brief Opens an interactive shell or runs a command inside a WSL distro.

local exec_target = require("sandbox.util.exec_target")

local M = {}

local unpack = table.unpack or unpack
local api = vim.api

---@param name string
---@param command string[]|nil Optional command; defaults to the distro's default shell.
function M.exec_in_distro(name, command)
  local args

  if command and #command > 0 then
    -- Explicit command: wsl -d <name> -- <cmd> [args...]
    args = { "wsl", "-d", name, "--", unpack(command) }
  else
    -- No command: drops into the default login shell of the distro
    args = { "wsl", "-d", name }
  end

  vim.cmd("vnew")
  local buf = vim.api.nvim_get_current_buf()
  -- `jobstart({ term = true })` replaces the deprecated `termopen`, but only
  -- exists from 0.11; older supported versions fall back to the old call.
  if vim.fn.has("nvim-0.11") == 1 then
    require("sandbox.util.start_text").jobstart(require("sandbox.util.start_argv")(args), { term = true })
  else
    ---@diagnostic disable-next-line: deprecated
    require("sandbox.util.start_text").termopen(require("sandbox.util.start_argv")(args))
  end
  -- After the start: a terminal job names its buffer term://..., a name set before it is lost.
  api.nvim_buf_set_name(buf, exec_target.free_name("sandbox://wsl/" .. name))
  vim.bo[buf].bufhidden = "wipe"
  api.nvim_set_current_buf(buf)
  api.nvim_feedkeys(vim.api.nvim_replace_termcodes("i", true, false, true), "n", true)
end

return M
