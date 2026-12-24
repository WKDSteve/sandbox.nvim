---@module 'sandbox.util.devcontainer_name'
--- The container of a devcontainer project: its name, and which existing container is the project's.
---
--- The name ends in a short hash of the project's path, so two projects whose folders are called alike do not share a
--- container. Up to 2026-12 it was made of the folder's name alone; a container of that name is still used when its
--- mount says that it belongs to this folder (`resolve`).

local M = {}

local PREFIX = "sandbox-devcontainer-"

---@internal
--- The folder's name with the characters replaced that a container name may not have.
---@param dir string
---@return string
local function base_of(dir)
  return (vim.fs.basename(dir):gsub("[^%w_.-]", "_"))
end

---@internal
---@return boolean # drive letters, and folders that differ only in case are one
local function windows_paths()
  return vim.fn.has("win32") == 1 or vim.fn.has("wsl") == 1
end

--- One spelling for all the ways the same folder is written: `C:\a`, `c:/A/`, WSL's `/mnt/c/a` and the forms Docker
--- Desktop reports (`/run/desktop/mnt/host/c/a`, `/host_mnt/c/a`); a share of this WSL distro is its own Linux path.
--- Away from Windows only doubled and trailing slashes go: there `/mnt/c/A` and `/mnt/c/a` are two folders, and a
--- backslash is an ordinary character.
---@param path string
---@param windows? boolean  default: this machine is Windows or WSL
---@return string
function M.normalize(path, windows)
  if windows == nil then
    windows = windows_paths()
  end
  if windows then
    if path:find("^%a:") or path:find("^\\\\") then
      path = path:gsub("\\", "/")
    end
    local distro, inside = path:match("^//[wW][sS][lL]%$/([^/]+)(.*)$")
    if not distro then
      distro, inside = path:match("^//[wW][sS][lL]%.[lL][oO][cC][aA][lL][hH][oO][sS][tT]/([^/]+)(.*)$")
    end
    if distro then
      -- Folders inside a distro keep their case.
      local own = vim.env.WSL_DISTRO_NAME
      if own and own:lower() == distro:lower() then
        path = inside
      else
        path = "//wsl/" .. distro:lower() .. inside
      end
    else
      local drive, rest = path:match("^(%a):(.*)$")
      for _, mount in ipairs({ "/run/desktop/mnt/host", "/host_mnt", "/mnt" }) do
        if not drive then
          drive, rest = path:match("^" .. mount .. "/(%a)(/.*)$")
        end
        if not drive then
          drive = path:match("^" .. mount .. "/(%a)$")
          rest = "/"
        end
      end
      if drive then
        path = vim.fn.tolower(drive .. ":" .. rest)
      elseif path:find("^//") then
        path = vim.fn.tolower(path)
      end
    end
  end
  local share = windows and path:find("^//") and "/" or ""
  path = share .. path:gsub("/+", "/")
  if #path > 1 then
    path = path:gsub("/$", "")
  end
  return path
end

--- Whether two paths name the same folder: as written, or once their links are followed.
---@param a string
---@param b string
---@param windows? boolean  see `normalize`
---@return boolean
function M.same_folder(a, b, windows)
  if M.normalize(a, windows) == M.normalize(b, windows) then
    return true
  end
  local real_a, real_b = vim.uv.fs_realpath(a) or a, vim.uv.fs_realpath(b) or b
  return M.normalize(real_a, windows) == M.normalize(real_b, windows)
end

--- The container name of the project at `dir`: always the same for a folder, whichever way it is written.
---@param dir string
---@param windows? boolean  see `normalize`
---@return string
function M.of(dir, windows)
  local id = M.normalize(vim.uv.fs_realpath(dir) or dir, windows)
  -- From the hashed path, not from `dir`: a link to the folder is the same project.
  return ("%s%s-%s"):format(PREFIX, base_of(id):sub(1, 60), vim.fn.sha256(id):sub(1, 10))
end

--- The name containers had before the hash.
---@param dir string
---@return string
function M.old(dir)
  return PREFIX .. base_of(dir)
end

---@internal
--- The host folders an inspected container has mounted, as the engine reports them and as they were asked for: Docker
--- Desktop reports a folder of its own machine for some.
---@param info table
---@return string[]
local function mounted(info)
  local sources = {}
  for _, mount in ipairs(type(info.Mounts) == "table" and info.Mounts or {}) do
    if type(mount) == "table" and type(mount.Source) == "string" and (mount.Type == nil or mount.Type == "bind") then
      if not mount.Source:find("docker-desktop-bind-mounts", 1, true) and mount.Source ~= "" then
        sources[#sources + 1] = mount.Source
      end
    end
  end
  local host = type(info.HostConfig) == "table" and info.HostConfig or {}
  for _, bind in ipairs(type(host.Binds) == "table" and host.Binds or {}) do
    -- `<host>:<container>[:<options>]`; a drive letter has a colon of its own. A name without a slash is a volume.
    local drive, rest = tostring(bind):match("^(%a:)([/\\].*)$")
    local source = (rest or tostring(bind)):match("^(.-):/")
    if source and source:find("[/\\]") then
      sources[#sources + 1] = (drive or "") .. source
    end
  end
  return sources
end

---@internal
--- What `inspect` said about a container.
---@param result any
---@return "container"|"none"|"unknown" kind
---@return string|nil reason of "unknown"
local function read(result)
  if type(result) ~= "table" then
    return "unknown", "no answer"
  end
  if type(result.State) == "table" then
    return "container"
  end
  if result.RepoTags or result.RepoDigests then
    return "none" -- `inspect` finds images too, and the image of a build carries the container's name
  end
  local text = type(result[1]) == "string" and table.concat(result, "\n") or "unexpected answer of the engine"
  local lower = text:lower()
  if lower:find("no such object", 1, true) or lower:find("no such container", 1, true) then
    return "none"
  end
  return "unknown", text
end

---@internal
---@param info table an inspected container
---@return boolean
local function is_running(info)
  return info.State.Running == true or info.State.Status == "running"
end

---@class Sandbox.Devcontainer.Found
---@field name string  the container of this project, or the name to create it under
---@field exists? boolean  a container of this name is there and is the project's
---@field running? boolean  only with `exists`
---@field unreadable? string  a container of the old name exists and nobody can say whose it is: its name

--- Find the project's container. Only asks the engine, never changes a container.
---@param engine table active ContainerEngine
---@param dir string
---@param on_done fun(found: Sandbox.Devcontainer.Found)
function M.resolve(engine, dir, on_done)
  local name, old = M.of(dir), M.old(dir)
  local inspect = require("sandbox.core.usecases.containers.inspect_container")
  inspect(engine, name, function(current)
    local now = read(current)
    if now == "container" then
      on_done({ name = name, exists = true, running = is_running(current) })
      return
    end
    -- "unknown": the engine does not answer, which the command itself reports.
    if now == "unknown" then
      on_done({ name = name })
      return
    end
    inspect(engine, old, function(before)
      local kind = read(before)
      if kind == "none" then
        on_done({ name = name })
        return
      end
      local sources = kind == "container" and mounted(before) or {}
      for _, source in ipairs(sources) do
        if M.same_folder(source, dir) then
          on_done({ name = old, exists = true, running = is_running(before) })
          return
        end
      end
      on_done({ name = name, unreadable = #sources == 0 and old or nil })
    end)
  end)
end

return M
