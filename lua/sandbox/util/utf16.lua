---@module 'sandbox.util.utf16'
---@brief `wsl.exe` answers in UTF-16 LE; everything else here is UTF-8.

local M = {}

---@param text string raw output of a process
---@return string text in UTF-8; unchanged when it holds no NUL byte, i.e. is no UTF-16
function M.decode(text)
  if type(text) ~= "string" or not text:find("%z") then
    return text
  end
  -- A command can print text of its own behind wsl's: an odd byte count is no UTF-16.
  local decoded = #text % 2 == 0 and vim.iconv(text, "utf-16le", "utf-8") or nil
  local out = (decoded or text:gsub("%z", "")):gsub("^\239\187\191", "")
  return out
end

return M
