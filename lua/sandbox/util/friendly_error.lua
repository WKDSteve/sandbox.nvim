---@module 'sandbox.util.friendly_error'
--- Turns a raw adapter error (often multi-line docker/podman/wsl CLI stderr)
--- into a short, human-readable message suitable for a single vim.notify
--- popup. Common daemon-unreachable failures are mapped to an actionable
--- message; anything else falls back to the first line of the raw text,
--- capped in length. The full raw text should still be logged separately
--- via sandbox.logger for postmortem debugging.

--- How much of an unrecognized error survives into the notification.
---
--- `max_error_length`: the cap exists so one popup cannot become a wall of
--- docker stderr, but it is exactly the long messages where the cut-off part
--- is the part you needed. The full raw text is still logged via
--- `sandbox.logger` either way.
---@return integer
local function max_len()
  local ok, config = pcall(require, "sandbox.config")
  if not ok then
    return 200
  end
  local n = (config.options or {}).max_error_length
  return (type(n) == "number" and n > 0) and n or 200
end

local DOCKER_UNREACHABLE = "Docker daemon not reachable - is Docker Desktop running?"
local PODMAN_UNREACHABLE = "Podman not reachable - is the podman machine/service running?"

--- @type { pattern: string, message: string }[]
local KNOWN_PATTERNS = {
  { pattern = "docker daemon is not running", message = DOCKER_UNREACHABLE },
  { pattern = "cannot connect to the docker daemon", message = DOCKER_UNREACHABLE },
  { pattern = "error during connect", message = DOCKER_UNREACHABLE },
  { pattern = "dockerdesktoplinuxengine", message = DOCKER_UNREACHABLE },
  { pattern = "cannot connect to podman", message = PODMAN_UNREACHABLE },
  { pattern = "unable to connect to podman socket", message = PODMAN_UNREACHABLE },
}

--- A line the CLI wrote on the way, not the reason it failed: logrus' `level=warning msg=...` (docker compose says
--- so about an obsolete `version:` key before every command) and `WARN[0000] ...`, and a plain `WARNING: ...`.
---@param line string
---@return boolean
local function is_warning(line)
  return line:find("level=warning", 1, true) ~= nil or line:find("^WARN%[") ~= nil or line:find("^WARNING:") ~= nil
end

---@internal
--- @param raw_err string|nil
--- @return string
local function first_line(raw_err)
  if not raw_err or raw_err == "" then
    return "unknown error"
  end

  -- The first line that says something, a warning only when there is nothing else.
  local line, warning
  for part in raw_err:gmatch("[^\r\n]+") do
    part = vim.trim(part)
    if part ~= "" then
      if not is_warning(part) then
        line = part
        break
      end
      warning = warning or part
    end
  end
  line = line or warning
  if not line then
    return "unknown error"
  end

  local cap = max_len()
  if #line > cap then
    -- Say where the rest is, not just that there is a rest. The full raw text
    -- goes to `sandbox.logger` on every error either way, but a reader who
    -- only ever sees "..." has no reason to suspect a log exists -- and it is
    -- precisely the long messages where the cut-off half is the one needed.
    -- Cut between two characters, not inside one.
    line = line:sub(1, cap + vim.str_utf_start(line, cap + 1)) .. "… (full text: :LibLogger show)"
  end

  return line
end

--- @param raw_err string|nil
--- @return string
return function(raw_err)
  if raw_err then
    local lower = raw_err:lower()
    for _, entry in ipairs(KNOWN_PATTERNS) do
      if lower:find(entry.pattern, 1, true) then
        return entry.message
      end
    end
  end

  return first_line(raw_err)
end
