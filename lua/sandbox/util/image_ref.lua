---@module 'sandbox.util.image_ref'
--- How to name an image in a command: `repository:tag`, or its id when it has no such name. An image whose tag moved
--- on to a newer build keeps its repository and shows `<none>` as its tag; `nginx:<none>` is no reference any engine
--- accepts, so its row could be neither inspected nor removed.

---@param name any
---@return boolean
local function usable(name)
  return type(name) == "string" and name ~= "" and name:sub(1, 1) ~= "<"
end

---@param repository string|nil
---@param tag string|nil
---@param id string|nil
---@return string|nil
return function(repository, tag, id)
  if usable(repository) and usable(tag or "latest") then
    return repository .. ":" .. (tag or "latest")
  end
  return id
end
