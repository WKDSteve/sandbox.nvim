---@module 'sandbox.util.devcontainer_vars'
--- The strings of a devcontainer.json with their variables filled in, and the folder the project is mounted at --
--- which `build` mounts and `attach` opens its shell in.

local M = {}

---@internal
--- devcontainer.json is external input (a checked-out repository's file,
--- not just the user's own typo), and JSONC `null` decodes to `vim.NIL`
--- (truthy userdata) rather than Lua `nil` -- an `or` default does not catch
--- it. Reject anything that is not a genuine string before it is
--- concatenated into a path or shell argument.
--- @param v any
--- @return string|nil
local function safe_string(v)
  if v == vim.NIL or type(v) ~= "string" then
    return nil
  end
  return v
end

--- Fill in the variables a devcontainer.json may use: `${localWorkspaceFolder}`, `${containerWorkspaceFolder}`, their
--- `...Basename` forms and `${localEnv:NAME}` / `${localEnv:NAME:default}`. Any other one is left as written.
--- @param text string
--- @param vars table<string, string>
--- @return string
function M.substitute(text, vars)
  return (
    text:gsub("%${([^}]*)}", function(var)
      local env, default = var:match("^localEnv:([^:]+):?(.*)$")
      if env then
        return vim.env[env] or default
      end
      return vars[var] -- nil keeps the text
    end)
  )
end

--- `v` filled in, or nil when it is no string.
--- @param v any
--- @param vars table<string, string>
--- @return string|nil
function M.text_of(v, vars)
  local text = safe_string(v)
  return text and M.substitute(text, vars)
end

--- The variables of the project at `workspace_dir`, and the folder in the container it is mounted at.
--- @param config table parsed devcontainer.json
--- @param workspace_dir string
--- @return table<string, string> vars
--- @return string workspace_folder
function M.of(config, workspace_dir)
  local vars = {
    localWorkspaceFolder = workspace_dir,
    localWorkspaceFolderBasename = vim.fs.basename(workspace_dir),
  }
  local folder = M.text_of(config.workspaceFolder, vars) or ("/workspaces/" .. vim.fs.basename(workspace_dir))
  vars.containerWorkspaceFolder = folder
  vars.containerWorkspaceFolderBasename = vim.fs.basename(folder)
  return vars, folder
end

return M
