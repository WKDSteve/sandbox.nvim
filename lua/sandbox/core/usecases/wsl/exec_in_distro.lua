---@module 'sandbox.core.usecases.wsl.exec_in_distro'
--- Use case: Open a shell or run a command inside a WSL distro

---@param engine WslEngine
---@param name string
---@param command string[]|nil
return function(engine, name, command)
  return engine.exec_in_distro(name, command)
end
