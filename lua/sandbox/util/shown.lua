---@module 'sandbox.util.shown'
--- How a question names what it is about: a bare id tells nobody which row it was.

local M = {}

--- `name (id)`, or the id alone when there is no other name.
---@param name string|nil
---@param id string
---@return string
function M.with_id(name, id)
  if type(name) == "string" and name ~= "" and name ~= id then
    return ("%s (%s)"):format(name, id)
  end
  return id
end

--- The name an image's row shows, also when no command takes it (`nginx:<none>`); nil for a row without any.
---@param repository any
---@param tag any
---@return string|nil
function M.image(repository, tag)
  if type(repository) ~= "string" or repository == "" or repository:sub(1, 1) == "<" then
    return nil
  end
  return repository .. ":" .. (type(tag) == "string" and tag ~= "" and tag or "latest")
end

return M
