-- TESTS/sheets/_live.lua -- the child editor of a sheet that runs against a real Podman engine. Not a sheet
-- (`testing.sheet` only reads *.sheet.lua); a sheet's first step runs it with `dofile`, the child's cwd is the
-- project root.
--
-- Builds on _real.lua (nothing of the plugin replaced, `confirm_destructive = false`), but the sheet names no
-- `fakes`: `podman` is the engine of this machine. Every resource a sheet makes is named `sbx-test*` and removed by
-- `_G.cleanup()` at the start and at the end of the sheet; nothing is pulled (the base image must already be there,
-- the sheets' `requires` say so), so no sheet reaches the network. A sheet that uses this file names no `feature`:
-- it runs only where Podman runs (testing.nvim docs/SHEETS.md, feature sheets are not skipped under CI).

dofile(vim.fn.getcwd() .. "/TESTS/sheets/_real.lua")

---The image every container of the live sheets starts from; it is never pulled.
_G.BASE = "docker.io/library/ubuntu:24.04"

---Run `podman <args>` and wait for it.
---@param args string[]
---@param opts? { cwd?: string, timeout?: integer }
---@return { code: integer, stdout: string, stderr: string }
function _G.pm(args, opts)
  opts = opts or {}
  local r =
    vim.system(vim.list_extend({ "podman" }, args), { text = true, cwd = opts.cwd }):wait(opts.timeout or 120000)
  return { code = r.code or -1, stdout = vim.trim(r.stdout or ""), stderr = vim.trim(r.stderr or "") }
end

---`_G.pm(args)`, or an error with what podman said.
---@param args string[]
---@param opts? { cwd?: string, timeout?: integer }
---@return string stdout
function _G.pm_ok(args, opts)
  local r = _G.pm(args, opts)
  if r.code ~= 0 then
    error(("podman %s: exit %d: %s"):format(table.concat(args, " "), r.code, r.stderr), 0)
  end
  return r.stdout
end

---The state of container `name` as podman reports it (`running`, `exited`, `paused`, ...), "" when there is none.
---@param name string
---@return string
function _G.state(name)
  local r = _G.pm({ "container", "inspect", "--format", "{{.State.Status}}", name })
  return r.code == 0 and r.stdout or ""
end

---Whether podman has `kind` (`image`, `volume`, `network`, `container`) `name`.
---@param kind string
---@param name string
---@return boolean
function _G.exists(kind, name)
  return _G.pm({ kind, "exists", name }).code == 0
end

---The non-empty lines of a podman listing.
---@param args string[]
---@return string[]
local function names(args)
  return vim.split(_G.pm(args).stdout, "\n", { trimempty = true })
end

---Remove every container, image, volume and network named sbx-test*, and the compose project of the sheets.
function _G.cleanup()
  local containers = names({ "ps", "-a", "--filter", "name=^sbx-test", "--format", "{{.Names}}" })
  if #containers > 0 then
    _G.pm(vim.list_extend({ "rm", "-f", "-t", "0" }, containers))
  end
  local images = names({ "images", "--filter", "reference=*sbx-test*", "--format", "{{.ID}}" })
  if #images > 0 then
    _G.pm(vim.list_extend({ "rmi", "-f" }, images))
  end
  for _, v in ipairs(names({ "volume", "ls", "--filter", "name=sbx-test", "--format", "{{.Name}}" })) do
    _G.pm({ "volume", "rm", "-f", v })
  end
  for _, n in ipairs(names({ "network", "ls", "--filter", "name=sbx-test", "--format", "{{.Name}}" })) do
    _G.pm({ "network", "rm", "-f", n })
  end
end

---A folder of this run.
---@return string
function _G.tempdir()
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  return dir
end

---Build image `tag` from a Dockerfile of `lines` (FROM is the base image, no pull) with podman itself.
---@param tag string
---@param lines string[]
---@return string dir the build context
function _G.build(tag, lines)
  local dir = _G.tempdir()
  vim.fn.writefile(lines, dir .. "/Dockerfile")
  _G.pm_ok({ "build", "--pull=never", "-q", "-t", tag, dir }, { timeout = 300000 })
  return dir
end

---The 1-based line of the current buffer that holds `part` (plain), nil when none does.
---@param part string
---@return integer|nil
function _G.row(part)
  for i, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(part, 1, true) then
      return i
    end
  end
  return nil
end

---Put the cursor on the row that holds `part`; an error when there is none.
---@param part string
function _G.go(part)
  local r = _G.row(part)
  if not r then
    error(("no row with %s in:\n%s"):format(part, _G.text()), 0)
  end
  vim.api.nvim_win_set_cursor(0, { r, 0 })
end

---The highlight group of the status prefix in the container list on the row that holds `part`.
---@param part string
---@return string|nil
function _G.status_hl(part)
  local r = _G.row(part)
  if not r then
    return nil
  end
  local ns = vim.api.nvim_create_namespace("sandbox_container_status")
  local m = vim.api.nvim_buf_get_extmarks(0, ns, { r - 1, 0 }, { r - 1, -1 }, { details = true })[1]
  return m and m[4].hl_group or nil
end

---The text of every terminal buffer, joined.
---@return string
function _G.terminals()
  local out = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "terminal" then
      out[#out + 1] = table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n")
    end
  end
  return table.concat(out, "\n")
end

---The text of the buffer named `sandbox.nvim://<suffix>` (any buffer whose name holds it), "" when there is none.
---@param part string
---@return string
function _G.buftext(part)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_get_name(b):gsub("\\", "/"):find(part, 1, true) then
      return table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n")
    end
  end
  return ""
end

_G.cleanup()
