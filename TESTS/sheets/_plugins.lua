-- TESTS/sheets/_plugins.lua -- where a plugin is that this repository does not depend on, for the sheets that need it
-- (telescope.nvim). Not a sheet; loaded with `dofile` while the cwd is still the project root, in `requires` and in
-- the first step. Without the plugin such a sheet is a reported skip. The installed copy is only put on the
-- runtimepath: its code runs in the sheet's sandbox, nothing writes to it.

local M = {}

---The directory of the plugin `name`: $<NAME>_DIR, .deps/<name>, beside this checkout, or where lazy.nvim installs it.
---@param name string
---@return string|nil
function M.dir(name)
  local root = vim.fs.normalize(vim.fn.getcwd())
  local home = vim.fs.normalize(vim.uv.os_homedir() or "")
  local places = {
    vim.env[name:upper():gsub("[^%w]", "_") .. "_DIR"] or "",
    root .. "/.deps/" .. name,
    vim.fs.dirname(root) .. "/" .. name,
    (
      vim.env.LOCALAPPDATA and vim.fs.normalize(vim.env.LOCALAPPDATA) .. "/nvim-data"
      or home .. "/.local/share/nvim"
    )
      .. "/lazy/"
      .. name,
  }
  for _, dir in ipairs(places) do
    if dir ~= "" and vim.fn.isdirectory(dir .. "/lua") == 1 then
      return dir
    end
  end
  return nil
end

---Whether every plugin named is there.
---@param ... string
---@return boolean
function M.has(...)
  for _, name in ipairs({ ... }) do
    if not M.dir(name) then
      return false
    end
  end
  return true
end

---Put the plugins on the runtimepath and source their `plugin/` files, as a plugin manager does.
---@param ... string
function M.add(...)
  for _, name in ipairs({ ... }) do
    local dir = assert(M.dir(name), name .. " is not there")
    vim.opt.rtp:append(dir)
    for _, file in ipairs(vim.fn.glob(dir .. "/plugin/*.{lua,vim}", true, true)) do
      vim.cmd.source(vim.fn.fnameescape(file))
    end
  end
end

return M
