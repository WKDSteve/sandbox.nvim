---@module 'sandbox.util.start_argv'
--- The argv of a program this plugin starts, never one of the current folder.
---
--- Windows looks for a bare program name in the current folder before $PATH, and so do `vim.system` and
--- `jobstart`: a cloned project that holds a `docker.exe` would have it started. `lib.nvim.cross.executable` answers
--- with the program of $PATH (a name with a folder in it, and every other system, stay as they are). With a
--- lib.nvim that does not have that yet, the argv is used as it is.

---@param argv string[]
---@param opts? table  `Lib.Cross.Executable.ProgramOpts`
---@return string[]
return function(argv, opts)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.argv) == "function" then
    return executable.argv(argv, opts)
  end
  return argv
end
