---@module 'sandbox.util.compose_file'
--- Detect a docker-compose/compose/podman-compose file in the cwd or an
--- ancestor directory, matching the filenames docker compose/podman compose
--- look for themselves. Also a static peek at what it declares
--- (`M.services`), entirely separate from asking an engine.

-- In `docker compose`'s own order: with two of them in one directory the command must act on the file compose would.
local CANDIDATES = {
  "compose.yaml",
  "compose.yml",
  "docker-compose.yml",
  "docker-compose.yaml",
  "podman-compose.yml",
  "podman-compose.yaml",
}

local M = {}

--- @return string|nil path to the nearest compose file, searching upward from cwd
function M.find()
  -- Not `vim.fs.find`: it puts its result through `vim.fs.normalize`, which fills in environment variables, and a
  -- directory may really be called `$HOME-app`. The path goes to `compose -f`, so it must be the one that was found.
  local dir = vim.fs.normalize(vim.fn.getcwd(), { expand_env = false })
  while true do
    for _, name in ipairs(CANDIDATES) do
      local path = vim.fs.joinpath(dir, name)
      if vim.uv.fs_stat(path) then
        return path
      end
    end

    local parent = vim.fs.dirname(dir)
    if not parent or parent == dir then
      return nil
    end
    dir = parent
  end
end

--- `text` without the quotes around it or the comment behind it: the value of a one-line YAML or `.env` entry.
---@param text string
---@return string
local function scalar(text)
  text = vim.trim(text)
  return text:match('^"([^"]*)"') or text:match("^'([^']*)'") or vim.trim((text:gsub("%s+#.*$", "")))
end

--- The value of the first line of `path` that `pattern` captures one from.
---@param path string
---@param pattern string
---@return string|nil
local function first_value(path, pattern)
  local content = require("lib.nvim.fs.read")(path)
  for line in (content or ""):gmatch("[^\r\n]+") do
    local value = line:match(pattern)
    if value and scalar(value) ~= "" then
      return scalar(value)
    end
  end
  return nil
end

--- The project name compose gives the file at `path`, in compose's own order: `COMPOSE_PROJECT_NAME` (the environment,
--- then the `.env` beside the file), the file's top-level `name:`, the name of its directory in lower case without
--- the characters a project name cannot have. A static read, for showing it to the user.
---@param path string
---@param override? string  its override file, whose `name:` wins
---@return string|nil name nil when it cannot be told, e.g. a name made of variables
function M.project_name(path, override)
  local dir = vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(path, ":p"), { expand_env = false }))
  local name = vim.env.COMPOSE_PROJECT_NAME
  if not name or name == "" then
    name = first_value(dir .. "/.env", "^%s*COMPOSE_PROJECT_NAME%s*=(.*)$")
      or (override and first_value(override, "^name%s*:%s(.*)$"))
      or first_value(path, "^name%s*:%s(.*)$")
  end
  if not name then
    name = vim.fs.basename(dir):lower():gsub("[^%w_-]", ""):gsub("^[_-]+", "")
  end
  if name == "" or name:find("$", 1, true) then
    return nil
  end
  return name
end

--- The service names declared under `services:` in the compose file at
--- `path`, sorted. A static read of the file itself -- unlike
--- `compose_commands.ps` (asks the engine what is actually running), this
--- costs nothing and works whether or not the engine, or even the compose
--- CLI, is installed.
---
--- Decoded with `lib.lua.yaml` -- the same deliberately minimal decoder
--- `data.nvim`'s `:YAML` commands use (no anchors, no flow style; see that
--- module's own doc comment). A compose file leaning on YAML anchors
--- (`&defaults`/`<<: *defaults` for shared service config) will not decode
--- correctly here -- that surfaces as `nil, err` rather than a wrong
--- answer, so a caller can fall back to `docker compose config --services`
--- for that case rather than trust a silently incomplete list.
---@param path string
---@return string[]|nil services sorted service names
---@return string|nil err
function M.services(path)
  local content, read_err = require("lib.nvim.fs.read")(path)
  if not content then
    return nil, "cannot be read: " .. tostring(read_err)
  end

  local decoded, decode_err = require("lib.lua.yaml").simple_parse(content)
  if not decoded then
    return nil, decode_err or "invalid YAML"
  end

  local services = decoded.services
  -- An empty `services:` is nil or lib.nvim's null marker, depending on its version; the marker is an empty table.
  if type(services) ~= "table" or require("lib.lua.null").is_null(services) then
    return nil, "no 'services:' key found"
  end
  if vim.islist(services) then
    -- A real compose file's `services:` is a map (service name -> config);
    -- a list here is malformed input. Reject it rather than iterating it
    -- with `pairs` below, which would silently hand back stringified
    -- array indices ("1", "2", ...) as if they were service names.
    return nil, "'services:' is a list, not a map of service name -> config"
  end

  ---@type string[]
  local names = {}
  for name in pairs(services) do
    names[#names + 1] = tostring(name)
  end
  table.sort(names)
  return names, nil
end

return M
