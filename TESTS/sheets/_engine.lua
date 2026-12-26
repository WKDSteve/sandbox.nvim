-- TESTS/sheets/_engine.lua -- the child editor of a sheet that works against an engine with a memory. Not a sheet
-- (`testing.sheet` only reads *.sheet.lua); a sheet's first step runs it with `dofile`, the child's cwd is the
-- project root.
--
-- Nothing of the plugin is replaced: it starts `docker`, `podman`, `nerdctl` and `wsl` as it does for a user, and
-- _engine.sh answers under those names from a temp folder that is first on the PATH. Unlike the silent stand-ins of
-- _real.lua it keeps containers, images and logins, so a list shows what the command before it really changed. Every
-- call is recorded with its exact argv, its cwd and its environment. `confirm_destructive` keeps its default (true).
-- The script is `sh`: these sheets are a skip on Windows.

vim.opt.shortmess:append("I")
vim.o.swapfile = false
vim.o.hidden = true

---The project root (the child's cwd when the first step runs).
_G.root = vim.fs.normalize(vim.fn.getcwd())

---A fresh, empty temp folder by its real path (the stand-in names folders as `pwd` does).
---@return string
function _G.tempdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return assert(vim.uv.fs_realpath(dir))
end

local bin = _G.tempdir()
_G.state = bin .. "/state"
vim.fn.mkdir(_G.state, "p")
for _, name in ipairs({ "docker", "podman", "nerdctl", "wsl" }) do
  assert(vim.uv.fs_copyfile(_G.root .. "/TESTS/sheets/_engine.sh", bin .. "/" .. name))
  assert(vim.uv.fs_chmod(bin .. "/" .. name, 493)) -- 0755
end
-- Only the stand-ins and the system's own tools; an engine of this machine in /usr/bin comes after them.
vim.env.PATH = bin .. ":/usr/bin:/bin"
for _, name in ipairs({ "docker", "podman", "nerdctl", "wsl" }) do
  require("lib.nvim.core").forget_exec(name) -- looked up when the plugin loaded, with the PATH of before
end

---Write `lines` to `path`, creating its folder.
---@param path string
---@param lines string[]
function _G.write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
end

---Write one line to a file of the state of `engine` (`secret`, `stopped`, `slow`); nil deletes the file.
---@param engine string
---@param file string
---@param line string|nil
function _G.set(engine, file, line)
  local path = ("%s/%s/%s"):format(_G.state, engine, file)
  if line then
    _G.write(path, { line })
  else
    vim.uv.fs_unlink(path)
  end
end

---A container that is there before the sheet starts.
---@param engine string
---@param name string
---@param state string
function _G.container(engine, name, state)
  _G.set(engine, "c/" .. name, ("%s0000|%s|alpine||"):format(vim.fn.sha256(name):sub(1, 12), state))
  vim.fn.mkdir(("%s/%s/root/%s/tmp"):format(_G.state, engine, name), "p")
end

---The id of a container made with `_G.container`.
---@param name string
---@return string
function _G.id(name)
  return vim.fn.sha256(name):sub(1, 12) .. "0000"
end

---An image that is there before the sheet starts.
---@param engine string
---@param id string
---@param repository string
---@param tag string
function _G.image(engine, id, repository, tag)
  _G.set(engine, "i/" .. id, ("%s|%s|%s|7.8MB"):format(id, repository, tag))
end

---The state of a container as the stand-in keeps it ("running", "exited", "paused"), "" when there is none.
---@param engine string
---@param name string
---@return string
function _G.is(engine, name)
  local path = ("%s/%s/c/%s"):format(_G.state, engine, name)
  -- The stand-in is another process: it may delete the file between any check and the read.
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then
    return ""
  end
  return vim.split(lines[1] or "", "|", { plain = true })[2] or ""
end

---@class Sandbox.Sheets.Call
---@field program string
---@field cwd string
---@field argv string[]
---@field env table<string, string>

---Every call of a stand-in so far, in order.
---@return Sandbox.Sheets.Call[]
function _G.calls()
  local out, now = {}, nil
  local path = _G.state .. "/calls.log"
  for _, l in ipairs(vim.fn.filereadable(path) == 1 and vim.fn.readfile(path) or {}) do
    local key, value = l:match("^(%w+)=(.*)$")
    if key == "program" then
      now = { program = value, argv = {}, env = {} }
    elseif l == "end" then
      out[#out + 1] = now
    elseif now and key == "cwd" then
      now.cwd = value
    elseif now and key == "arg" then
      now.argv[#now.argv + 1] = value
    elseif now and key == "env" then
      local name, v = value:match("^([^=]+)=(.*)$")
      if name then
        now.env[name] = v
      end
    end
  end
  return out
end

local mark = 0

---Forget the calls so far.
function _G.clear()
  mark = #_G.calls()
end

---The calls since `clear()` that do something: the listings and probes a view makes on its own are left out.
---@return Sandbox.Sheets.Call[]
function _G.acts()
  local quiet = { ps = true, images = true, version = true, info = true, ["--list"] = true }
  local out = {}
  for i, c in ipairs(_G.calls()) do
    if i > mark and not quiet[c.argv[1]] and c.argv[2] ~= "ls" then
      out[#out + 1] = c
    end
  end
  return out
end

---The calls since `clear()` are exactly these, each with exactly this argv; an error that shows the others.
---@param want string[][] { program, argument, ... }
---@param any_order? boolean calls of a batch run side by side
---@return boolean
function _G.did(want, any_order)
  local got = vim.tbl_map(function(c)
    return vim.list_extend({ c.program }, c.argv)
  end, _G.acts())
  if any_order then
    local function by_text(a, b)
      return vim.inspect(a) < vim.inspect(b)
    end
    table.sort(got, by_text)
    table.sort(want, by_text)
  end
  return vim.deep_equal(got, want) or error("calls: " .. vim.inspect(got), 0)
end

---Whether the screen as drawn (floats included) shows `part` on one row.
---@param part string
---@return boolean
function _G.on_screen(part)
  vim.cmd("redraw")
  for row = 1, vim.o.lines do
    local cells = {}
    for col = 1, vim.o.columns do
      cells[col] = vim.fn.screenstring(row, col)
    end
    if table.concat(cells):find(part, 1, true) then
      return true
    end
  end
  return false
end

---The lines of a buffer (default the current one) as one string.
---@param buf? integer
---@return string
function _G.text(buf)
  return table.concat(vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false), "\n")
end

---Whether the focus is in a float: a question or an input waits for keys.
---@return boolean
function _G.asked()
  return vim.api.nvim_win_get_config(0).relative ~= ""
end

---Put the cursor on the row of the current buffer that holds `part`; an error when there is none.
---@param part string
function _G.go(part)
  for i, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(part, 1, true) then
      vim.api.nvim_win_set_cursor(0, { i, 0 })
      return
    end
  end
  error(("no row with %s in:\n%s"):format(part, _G.text()), 0)
end

---Whether a toast of sandbox so far holds `part`.
---@param part string
---@return boolean
function _G.noted(part)
  for _, entry in ipairs(require("lib.nvim.notify.popup").history("sandbox")) do
    if tostring(entry.message):find(part, 1, true) then
      return true
    end
  end
  return false
end

---Before the next command: normal mode, one window on an empty buffer, earlier terminals ended, calls forgotten.
function _G.fresh()
  vim.cmd("stopinsert")
  vim.cmd("enew")
  vim.cmd("silent! only")
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].buftype == "terminal" then
      vim.api.nvim_buf_delete(b, { force = true })
    end
  end
  _G.clear()
end

require("sandbox").setup({})
vim.g.sandbox_engine = "docker"
