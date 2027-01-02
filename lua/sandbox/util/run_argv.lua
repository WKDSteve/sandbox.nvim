---@module 'sandbox.util.run_argv'
--- Argv runner on lib.nvim's cross.run_argv (lib.nvim is a hard dependency, docs/installation.md).

local lib_run_argv = require("lib.nvim.cross.run_argv")
local exit_code = require("sandbox.util.exit_code")
-- An optional, newer lib.nvim submodule (LUA-05): a completed env (PATH + session vars --
-- docker/podman/nerdctl's socket/context binding is exactly the session-bound-auth problem this
-- module fixes) for container CLIs that are easy to miss from a non-login Neovim start.
local ok_env, spawn_env = pcall(require, "lib.nvim.cross.run.env")

local M = {}

---@class Sandbox.ExecOpts
---@field progress? boolean
---@field stdout_only? boolean
---@field input? string
---@field timeout_ms? integer limit of the async path (none without it)
---@field sync_timeout_ms? integer limit of the blocking path (default `M.SYNC_TIMEOUT_MS`)

--- Longest the synchronous path waits for a command unless the caller names its own limit. The editor stands
--- still for that long at most, where a daemon that hangs (rather than refuses) would otherwise hold it for good.
M.SYNC_TIMEOUT_MS = 10000

--- The synchronous limit of the commands whose duration grows with the data they move (`cp`, `load`, `save`,
--- `wsl --export`/`--import`/`--set-version`).
M.TRANSFER_TIMEOUT_MS = 30 * 60 * 1000

---`lib.nvim.cross.run_argv.run_blocking_captured` takes no opts (no time
---limit, no env), so route through `vim.system` directly, with a completed
---env when lib.nvim's env module is installed; the unenriched `run_argv`
---call is left for an old Neovim without `vim.system`, and has no limit.
---
---A command that is not finished within the limit is killed. `wait` allows the
---same time once more for its pipes to close, so a command whose child keeps
---them open holds the editor for up to twice the limit.
---@param cmd string[]
---@param input? string
---@param timeout_ms? integer default `M.SYNC_TIMEOUT_MS`
---@return boolean ok
---@return string output stdout; for a command stopped at the limit, a message that says so
function M.run_blocking_captured(cmd, input, timeout_ms)
  if vim.system then
    local limit = timeout_ms or M.SYNC_TIMEOUT_MS
    local spawn_opts = { text = true, stdin = input }
    if ok_env then
      spawn_opts = spawn_env.apply(spawn_opts)
    end
    local sok, obj = pcall(function()
      return require("sandbox.util.start_text").system(require("sandbox.util.start_argv")(cmd), spawn_opts):wait(limit)
    end)
    if not sok then
      return false, require("sandbox.util.start_text").text(obj)
    end
    -- `wait` reports 124 for a process it killed at the limit, and nothing at all when the pipes outlived that.
    if not obj or obj.code == 124 then
      local name = vim.trim((cmd[1] or "") .. " " .. (cmd[2] or ""))
      return false, ("%s: not finished within %g s, stopped"):format(name, limit / 1000)
    end
    return exit_code(obj) == 0, obj.stdout or ""
  end
  return lib_run_argv.run_blocking_captured(cmd, input)
end

local ok_progress, progress_mod = pcall(require, "lib.nvim.progress")

---@internal
--- Normalize CRLF to LF in captured output, so the async path hands callers
--- exactly what the blocking one does.
---
--- `run_blocking_captured` gets this for free from `vim.system`'s
--- `text = true`, but that option only covers the stdout/stderr `vim.system`
--- captures itself. `run_async_captured` collects through a *function*
--- handler instead, and those chunks arrive raw whether `text` is set or not
--- (measured on Windows: `text = true` plus a function handler still yields
--- "alpha\r\nbeta\r\n"). Adding `text = true` to the async spawn options
--- would look like the fix and do nothing.
---
--- Without this, the same command parsed by the same adapter carries a
--- trailing CR on every line on Windows when the caller passed `on_done` and
--- not when it did not. The JSON-formatted adapters shrug it off -- a decoder
--- ignores trailing whitespace -- but `get_logs`, `top_container` and
--- `stats_container` split this output into lines and display them verbatim.
---
--- Applied to the joined output rather than per chunk on purpose: a CRLF pair
--- can straddle a chunk boundary, so a per-chunk substitution would miss
--- exactly the pairs that got split.
--- @param out string
--- @return string
local function normalize_eol(out)
  return (out:gsub("\r\n", "\n"))
end

---@internal
--- Join what a command wrote to both streams, in the order it arrived, without putting parts of the two
--- into one line: a chunk can end in the middle of a line, and the next one may be from the other
--- stream. As in `util.stream_lines`, a line is only completed by more of its own stream; it takes the
--- place of the chunk that completed it, and an unterminated rest comes last.
--- @param chunks { stream: "stdout"|"stderr", data: string }[]
--- @return string
local function join_streams(chunks)
  local parts, seen = {}, {}
  for i, chunk in ipairs(chunks) do
    parts[i] = chunk.data
    seen[chunk.stream] = true
  end
  local raw = table.concat(parts)
  -- One stream needs no sorting out, and the "\n" byte of UTF-16 (wsl.exe) is only half a line end.
  if not (seen.stdout and seen.stderr) or raw:find("%z") then
    return raw
  end

  local new_collector = require("lib.nvim.system.lines").collector
  local collectors = { stdout = new_collector(), stderr = new_collector() }
  local lines = {}
  for _, chunk in ipairs(chunks) do
    vim.list_extend(lines, collectors[chunk.stream].feed(chunk.data))
  end
  local rest_out, rest_err = collectors.stdout.flush(), collectors.stderr.flush()
  lines[#lines + 1] = rest_out
  lines[#lines + 1] = rest_err
  return table.concat(lines, "\n") .. ((rest_out or rest_err) and "" or "\n")
end

---@internal
--- Label a progress handle by the operation rather than the full argv: the
--- image reference is often a long registry URL that would push the useful
--- part ("docker pull") out of a statusline. `{"docker","pull","nginx"}`
--- becomes "docker pull nginx", but a 200-char digest ref is truncated.
--- @param cmd string[]
--- @return string
local function progress_label(cmd)
  local verb = table.concat({ cmd[1] or "", cmd[2] or "" }, " ")
  local subject = cmd[3]
  if not subject or subject:sub(1, 1) == "-" then
    return vim.trim(verb)
  end
  if #subject > 40 then
    subject = subject:sub(1, 39 + vim.str_utf_start(subject, 40)) .. "…"
  end
  return vim.trim(verb .. " " .. subject)
end

---@internal
--- Start an indicator for `cmd`, or nil when lib.nvim isn't installed. The
--- style is read lazily from the live config so `setup()` ordering never
--- matters, and the whole thing is a no-op when the installed lib.nvim predates
--- its `progress` submodule (an optional, newer submodule: LUA-05).
--- @param cmd string[]
--- @return table|nil
local function start_progress(cmd)
  if not ok_progress then
    return nil
  end
  local style = "auto"
  local ok_cfg, config = pcall(require, "sandbox.config")
  if ok_cfg then
    style = (config.options or {}).progress_style or style
  end
  local h = progress_mod.create({ title = "[sandbox.nvim]", style = style })
  h:update({ text = progress_label(cmd) })
  return h
end

--- Run `cmd` without blocking the UI thread, invoking `on_done(ok, output)`
--- once it exits. For long-running ops (`pull`, `prune`, `build`) where
--- `run_blocking_captured` would freeze Neovim until the process finishes.
---
--- Every caller gets a progress indicator for free: these commands are the
--- ones that can run for minutes (a `pull` over a slow link, a devcontainer
--- `build`) with nothing on screen until `on_done` fires. Cancelling it kills
--- the process, which the returned handle could already do - `on_cancel` just
--- routes the interactive styles ("float"/"kit") to the same `stop`.
--- `code` is passed as a third argument so callers can still report a bare
--- "exit code N" when the process failed without writing anything to stderr;
--- existing two-parameter callbacks simply ignore it.
--- `opts.progress = false` suppresses the indicator. That is for *ambient*
--- callers - the statusline component refreshing itself every few seconds -
--- where an indicator would be permanent noise rather than information. Every
--- user-initiated command should leave it on.
--- `opts.stdout_only = true` hands a *successful* command's stdout alone to
--- `on_done`, as `run_blocking_captured` does: for output that is parsed
--- (JSON lines), where a daemon warning on stderr would otherwise turn into a
--- parse error. A failed command still reports both streams -- the error is
--- on stderr.
--- `opts.input` is written to the command's stdin, which is then closed, as
--- `run_blocking_captured`'s second argument does (`registry login`'s
--- `--password-stdin`: a secret never goes on the command line).
--- `opts.timeout_ms` kills the command after that long (code 124). There is no
--- limit without it: nothing waits for an async command, and `pull` or `build`
--- take as long as they take.
--- @param cmd string[]
--- @param on_done fun(ok: boolean, output: string, code: integer)
--- @param opts? { progress?: boolean, stdout_only?: boolean, input?: string, timeout_ms?: integer }
--- @return table handle with a `:stop()` method
function M.run_async_captured(cmd, on_done, opts)
  local chunks = {}
  local out_chunks = {}

  local function collect_stderr(_, data)
    if data and data ~= "" then
      chunks[#chunks + 1] = { stream = "stderr", data = data }
    end
  end

  local function collect_stdout(_, data)
    if data and data ~= "" then
      out_chunks[#out_chunks + 1] = data
      chunks[#chunks + 1] = { stream = "stdout", data = data }
    end
  end

  local progress = nil
  if not (opts and opts.progress == false) then
    progress = start_progress(cmd)
  end

  local spawn_opts = {
    stdout = collect_stdout,
    stderr = collect_stderr,
    stdin = opts and opts.input or nil,
    timeout = opts and opts.timeout_ms or nil,
  }
  if ok_env then
    spawn_opts = spawn_env.apply(spawn_opts)
  end
  local spawn_ok, job = pcall(vim.system, require("sandbox.util.start_argv")(cmd), spawn_opts, function(obj)
    local code = exit_code(obj)
    vim.schedule(function()
      -- A cancelled job also exits non-zero, but `request_cancel` already
      -- closed the indicator with its own message - reporting "failed" on top
      -- of it would blame the user's own abort on the command.
      if progress and not progress.cancelled then
        -- Report the outcome, not just "done": a failed pull is the case where
        -- the user most wants to know the indicator stopped for a reason.
        if code == 0 then
          progress:finish(progress_label(cmd) .. " done")
        else
          progress:finish(progress_label(cmd) .. " failed (exit " .. tostring(code) .. ")")
        end
      end
      local stdout_only = code == 0 and opts and opts.stdout_only
      on_done(code == 0, normalize_eol(stdout_only and table.concat(out_chunks) or join_streams(chunks)), code)
    end)
  end)

  if not spawn_ok then
    -- `vim.system` throws synchronously (uv.spawn ENOENT and friends) rather
    -- than reporting a failed spawn through the exit callback -- without this,
    -- the progress indicator this function started above would sit in the
    -- statusline forever and `on_done` would never run.
    local err = require("sandbox.util.start_text").text(job)
    if progress then
      progress:finish(progress_label(cmd) .. " failed to start (" .. err .. ")")
    end
    vim.schedule(function()
      on_done(false, err, -1)
    end)
    return { stop = function() end }
  end

  job = job --[[@as vim.SystemObj]]

  local function stop()
    job:kill("sigterm")
  end

  if progress then
    progress:on_cancel(stop)
  end

  return { stop = stop }
end

--- One adapter body for both calling conventions: run `cmd`, hand
--- `(ok, output)` to `finish`, and deliver what `finish` returns.
---
--- Without `on_done` this is the synchronous contract the adapters always had
--- (`finish`'s values are returned). With it, the command runs through
--- `run_async_captured` -- progress indicator included -- and `finish`'s
--- values go to `on_done` instead; nothing is returned then. The parsing in
--- `finish` is shared, so the two paths cannot drift apart.
---
--- This is what lets a user command stop freezing the editor for the whole
--- daemon round-trip (380-640 ms per call measured, seconds for a `docker
--- start` or a `wsl -d <distro>` that boots the distro) while callers that
--- need the value right away (the hover preview, scripts) keep calling without
--- a callback.
--- @param cmd string[]
--- @param finish fun(ok: boolean, output: string): ...
--- @param on_done? fun(...)
--- @param opts? Sandbox.ExecOpts forwarded to `run_async_captured`; `input` (stdin) reaches the blocking path too,
---        and `sync_timeout_ms` is the limit of that path alone
--- @return ...
function M.captured(cmd, finish, on_done, opts)
  if on_done then
    M.run_async_captured(cmd, function(ok, output)
      on_done(finish(ok, output))
    end, opts)
    return
  end
  return finish(M.run_blocking_captured(cmd, opts and opts.input, opts and opts.sync_timeout_ms))
end

--- The `finish` of a command whose only answer is success or failure:
--- `true, nil` on exit 0, otherwise `false` and the command's output.
--- @param ok boolean
--- @param output string
--- @return boolean ok, string|nil err
function M.ok_or_err(ok, output)
  if not ok then
    return false, require("sandbox.util.utf16").decode(output) -- a wsl command's message
  end
  return true, nil
end

return M
