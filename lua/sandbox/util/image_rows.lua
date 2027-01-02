---@module 'sandbox.util.image_rows'
--- What `list_images` returns, as `{ id, repository, tag, size }` rows whichever engine it came from. docker's and
--- nerdctl's rows look like that already; podman's are its own JSON (`{ Id, Names, Size }`, all tags of an image in
--- one entry), and whoever read `repository` from them found nothing.

---@param images table[]
---@return { id?: string, repository?: string, tag?: string, size?: string }[]
return function(images)
  local out = {}
  for _, img in ipairs(require("sandbox.util.podman_image_rows")(images)) do
    if type(img) == "table" and (img.Id ~= nil or img.Names ~= nil) then
      local name = type(img.Names) == "table" and img.Names[1]
      local repository, tag
      if type(name) == "string" then
        repository, tag = name:match("^(.-):([^:/]+)$")
      end
      local bytes = tonumber(img.Size) --[[@as integer?]]
      out[#out + 1] = {
        id = type(img.Id) == "string" and img.Id:sub(1, 12) or nil,
        repository = repository or "<none>",
        tag = tag or "<none>",
        size = bytes and require("lib.lua.strings.format").format_bytes(bytes) or nil,
      }
    else
      out[#out + 1] = img
    end
  end
  return out
end
