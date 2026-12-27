---@module 'sandbox.util.compose_override'
--- The override file of a compose project, and the `compose -f ...` argv that names every file. Compose loads an
--- override only when it looks for the files itself; `-f <file>` alone left it out, so it is named here.

local M = {}

-- The files `docker compose` looks for itself. podman-compose's own names are not among them and stay alone.
local DEFAULTS = {
  ["compose.yaml"] = true,
  ["compose.yml"] = true,
  ["docker-compose.yml"] = true,
  ["docker-compose.yaml"] = true,
}

-- In compose's order: the first one beside the file is loaded with it, whatever either is called.
local OVERRIDES = {
  "compose.override.yml",
  "compose.override.yaml",
  "docker-compose.override.yml",
  "docker-compose.override.yaml",
}

--- What `-f` has to name for the project of `path`.
---@param path string  a file of `compose_file.find`
---@return string|string[] files `path`, or `{ path, override }`
function M.with(path)
  -- With `COMPOSE_FILE` set compose takes what it names, and no override of its own.
  local listed = require("sandbox.util.compose_file").listed()
  if listed then
    return #listed == 1 and listed[1] or listed
  end
  local base = vim.fs.basename(path)
  if not DEFAULTS[base] then
    return path
  end
  -- not `vim.fs.dirname`: it would fill in a `$NAME` of a directory's name (see `compose_file.find`)
  local dir = path:sub(1, #path - #base)
  for _, name in ipairs(OVERRIDES) do
    if vim.uv.fs_stat(dir .. name) then
      return { path, dir .. name }
    end
  end
  return path
end

--- `{ bin, "compose", "-f", <file>, [-f <file>...], <tail...> }`
---@param bin string
---@param files string|string[]
---@param ... string
---@return string[]
function M.argv(bin, files, ...)
  local argv = { bin, "compose" }
  for _, file in ipairs(type(files) == "table" and files or { files }) do
    vim.list_extend(argv, { "-f", file })
  end
  return vim.list_extend(argv, { ... })
end

return M
