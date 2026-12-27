--- Test helper: the name of a buffer as the plugin gave it.
---
--- The name the plugin set is the part from `sandbox://` on, with the separators
--- unified, so a directory in front of it does not count; any other name is given
--- back as it is. A spec about the raw name asks `nvim_buf_get_name` itself.

local M = {}

local SCHEME = "sandbox://"

--- @param name string A buffer name.
--- @return string
function M.clean(name)
  local unified = name:gsub("\\", "/")
  local at = unified:find(SCHEME, 1, true)
  return at and unified:sub(at) or name
end

--- @param buf integer
--- @return string
function M.of(buf)
  return M.clean(vim.api.nvim_buf_get_name(buf))
end

return M
