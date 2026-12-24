---@module 'sandbox.util.json'
--- Decode what an engine's list command prints. A `null` field comes out as nil, like a field that is not there:
--- `vim.fn.json_decode` makes `vim.NIL` of it, which is truthy, so `row.Names or "<no name>"` kept it and the first
--- comparison or concatenation raised.

--- @param text string
--- @return boolean ok
--- @return any value  what was decoded, or the error message; `null` for a whole document is an empty list
return function(text)
  local ok, value = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  if ok and (value == nil or value == vim.NIL) then
    return true, {}
  end
  return ok, value
end
