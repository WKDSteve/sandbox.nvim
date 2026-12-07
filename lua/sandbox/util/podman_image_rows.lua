---@module 'sandbox.util.podman_image_rows'
--- `podman images --format json` gives one entry per image; an image with
--- several tags carries them all in `Names`. `podman images` itself shows a
--- row per name, and so do the image list and the Telescope picker: a tag made
--- with `t` shows up, and a row's keys act on that very name.

---@param images table[] the raw podman entries ({Id, Names, Size})
---@return table[] one entry per name (an entry without names stays one)
return function(images)
  local rows = {}
  for _, img in ipairs(images) do
    local names = img.Names
    if type(names) == "table" and #names > 1 then
      for _, name in ipairs(names) do
        rows[#rows + 1] = vim.tbl_extend("force", img, { Names = { name } })
      end
    else
      rows[#rows + 1] = img
    end
  end
  return rows
end
