---@module 'sandbox.util.start_text'
---The text of a failed start with the program's name. lib.nvim starts a program that is not on $PATH as a path
---that cannot exist (`<not on PATH>`), and that path is not for a reader. Without that lib the text stays as it is.

local M = {}

---@param message any
---@return string
function M.text(message)
  local ok, plain = pcall(require, "lib.nvim.cross.executable.plain")
  if ok then
    return plain(message)
  end
  return tostring(message)
end

---@param start function
---@return any
local function started(start, ...)
  local ok, res = pcall(start, ...)
  if not ok then
    error(M.text(res), 0)
  end
  return res
end

---`vim.system`, with a raised error that names the program.
---@return vim.SystemObj
function M.system(argv, opts, on_exit)
  return started(vim.system, argv, opts, on_exit)
end

---`jobstart`, with a raised error that names the program.
---@return integer
function M.jobstart(argv, opts)
  return started(vim.fn.jobstart, argv, opts or vim.empty_dict())
end

---`termopen`, with a raised error that names the program.
---@return integer
function M.termopen(argv, opts)
  return started(vim.fn.termopen, argv, opts or vim.empty_dict())
end

return M
