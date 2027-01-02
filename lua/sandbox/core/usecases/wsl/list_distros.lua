---@module 'sandbox.core.usecases.wsl.list_distros'
--- Use case: List the installed WSL distros

---@param engine WslEngine
---@param on_done? fun(...) Passed straight through: when given, the adapter
---       runs asynchronously and delivers the same values to this callback.
---@param opts? Sandbox.ExecOpts Passed straight through, meaningful only with `on_done`.
---@return WslDistro[]|nil distros
---@return string|nil err
return function(engine, on_done, opts)
  return engine.list_distros(on_done, opts)
end
