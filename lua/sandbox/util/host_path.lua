---@module 'sandbox.util.host_path'
--- A path on this machine as the user typed it. The engine CLIs and wsl.exe are started without a shell, so a `~` at
--- the start reached them as it stands: a folder called "~" below the current one.

--- `~` and `~/...` (on Windows also `~\...`) with the home directory in its place; everything else as it is --
--- `~name`, a `~` further in, and `<container>:~/x`, which names a path inside the container.
---@generic T: string|nil
---@param path T
---@return T
return function(path)
  if type(path) ~= "string" or not (path == "~" or path:find("^~/") or path:find("^~\\")) then
    return path
  end
  local home = vim.uv.os_homedir()
  return home and (home .. path:sub(2)) or path
end
