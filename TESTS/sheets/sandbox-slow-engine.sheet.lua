-- The editor stays usable while the engine is slow (task abnahme-mit-echtem-daemon-editor-bleibt-bei-langen).
-- The engine is a `docker` script that needs 2.5 s for every call, probes included, a real process the plugin starts
-- the way it starts the engine of a user; no daemon is reached and nothing is installed. While a command waits for
-- it, a 25 ms timer in the editor measures its own gaps: an editor that waits for the engine shows a gap of seconds,
-- one that does not stays far below. A control step blocks the editor on purpose and must be seen. The scripts are
-- `sh`: the sheet is a skip on Windows (the real engine there is the business of the live sheets and the checklist).
local COMMANDS = {
  -- { command after `:Sandbox `, the words the engine call ends with }
  { "container start sbx-db", "start sbx-db" },
  { "container cp sbx-web:/etc/hostname ./h.txt", "cp sbx-web:/etc/hostname ./h.txt" },
  { "image list", "images" },
  { "volume list", "volume ls" },
  { "network list", "network ls" },
  { "registry logout ghcr.io", "logout ghcr.io" },
  { "image save alpine:edge sbx-img.tar", "save -o sbx-img.tar alpine:edge" },
  { "image load sbx-img.tar", "load -i sbx-img.tar" },
}

local steps = {
  {
    lua = [[
      vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      _G.root = vim.fs.normalize(vim.fn.getcwd())
      _G.dir = vim.fs.normalize(vim.fn.tempname())
      vim.fn.mkdir(_G.dir, "p")
      _G.log = _G.dir .. "/calls.log"
      local function script(name, lines)
        local path = _G.dir .. "/" .. name
        vim.fn.writefile(lines, path)
        vim.uv.fs_chmod(path, 493)
      end
      -- the engine: every call takes 2.5 s; SBX_FAIL=1 makes it answer as a stopped daemon does
      script("docker", {
        "#!/bin/sh",
        'echo "start $*" >> "' .. _G.log .. '"',
        "sleep 2.5",
        'if [ -n "$SBX_FAIL" ]; then echo "Cannot connect to the Docker daemon" >&2;'
          .. ' echo "done $*" >> "' .. _G.log .. '"; exit 1; fi',
        'case "$1" in version) echo "Docker version 24.0.0" ;; esac',
        'echo "done $*" >> "' .. _G.log .. '"',
        "exit 0",
      })
      -- podman and nerdctl are not installed on this machine: they fail at once
      for _, name in ipairs({ "podman", "nerdctl" }) do
        script(name, { "#!/bin/sh", "exit 127" })
      end
      vim.env.PATH = _G.dir .. ":/usr/bin:/bin"
      ---Whether the engine finished a call that ended with `words`.
      _G.done = function(words)
        for _, l in ipairs(vim.fn.filereadable(_G.log) == 1 and vim.fn.readfile(_G.log) or {}) do
          if l:sub(1, 5) == "done " and l:find(words, 1, true) then return true end
        end
        return false
      end
      -- the editor measures itself: the longest time between two ticks of a 25 ms timer
      _G.gap = { max = 0, ticks = 0, last = vim.uv.hrtime() }
      _G.gap_reset = function() _G.gap.max, _G.gap.ticks, _G.gap.last = 0, 0, vim.uv.hrtime() end
      _G.gap_timer = vim.uv.new_timer()
      _G.gap_timer:start(25, 25, function()
        local now = vim.uv.hrtime()
        local g = (now - _G.gap.last) / 1e6
        if g > _G.gap.max then _G.gap.max = g end
        _G.gap.ticks = _G.gap.ticks + 1
        _G.gap.last = now
      end)
      vim.cmd("enew")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three" })
      vim.cmd("normal! gg")
      require("sandbox").setup({})]],
    note = "a slow docker on the PATH, a timer that measures the editor's own gaps",
  },

  -- the control: an editor that waits shows its wait in the measure
  { lua = [[_G.gap_reset(); vim.uv.sleep(1500)]], note = "control: the editor blocks for 1.5 s" },
  { wait = [[_G.gap.ticks > 0]] },
  { expect = [[_G.gap.max > 1000]], note = "the measure sees the block (without this the other checks prove nothing)" },

  -- engine detection: the first command asks the engines, docker answers after 2.5 s
  { lua = [[_G.gap_reset()]] },
  { keys = ":Sandbox engine get<CR>", note = "the first command probes the engines" },
  { input = "j", note = "the cursor moves while the probe runs" },
  {
    wait = [[vim.api.nvim_win_get_cursor(0)[1] == 2 and not _G.done("version")]],
    note = "and the probe has not answered yet",
  },
  { wait = [[_G.done("version")]], timeout = 10000, note = "the probe answered" },
  { expect = [[_G.gap.max < 1200 and _G.gap.ticks > 40]], note = "engine detection: the editor was never held up" },
}

for i = 1, #COMMANDS do
  local cmd, words = COMMANDS[i][1], COMMANDS[i][2]
  steps[#steps + 1] = { lua = [[_G.gap_reset(); vim.cmd("stopinsert"); vim.cmd("only")]] }
  steps[#steps + 1] = { keys = ":Sandbox " .. cmd .. "<CR>", note = cmd }
  steps[#steps + 1] = { wait = ("_G.done(%q)"):format(words), timeout = 15000, note = cmd .. ": the engine answered" }
  steps[#steps + 1] = {
    expect = [[_G.gap.max < 1200 and _G.gap.ticks > 40]],
    note = cmd .. ": the editor was never held up while the engine took 2.5 s",
  }
end

local tail = {
  -- a stopped daemon: an error, no hang
  {
    lua = [[vim.env.SBX_FAIL = "1"; _G.gap_reset(); vim.cmd("only"); vim.cmd("enew")]],
    note = "the daemon is stopped",
  },
  { keys = ":Sandbox container start sbx-dead<CR>" },
  { wait = [[_G.done("start sbx-dead")]], timeout = 15000, note = "the engine failed" },
  {
    wait = [[(function()
      for _, e in ipairs(require("lib.nvim.notify.popup").history("sandbox")) do
        local m = tostring(e.message)
        if m:find("Failed to start container sbx-dead", 1, true) then return true end
      end
      return false
    end)()]],
    timeout = 5000,
    note = "the failure is reported",
  },
  { expect = [[_G.gap.max < 1200]], note = "and the editor was free all the time" },
  { lua = [[_G.gap_timer:stop(); _G.gap_timer:close(); vim.env.SBX_FAIL = nil]] },
}
for i = 1, #tail do
  steps[#steps + 1] = tail[i]
end

return {
  id = "sandbox.slow-engine",
  title = "sandbox.nvim: with an engine that needs 2.5 s per call the editor stays free, a failing engine is reported",
  task = "sandbox.nvim/abnahme-mit-echtem-daemon-editor-bleibt-bei-langen",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    { lua = [[vim.fn.has("win32") == 0]], reason = "the slow engine is an sh script (the live sheets cover Windows)" },
    { lua = [[vim.fn.executable("sh") == 1 and vim.fn.executable("sleep") == 1]], reason = "sh and sleep" },
  },
  steps = steps,
  manual = {
    "With a real Docker or Podman (WSL on Windows): big start, cp, save/load, wsl export keep the cursor free",
    "registry login with a real token: the password appears nowhere (:messages, process list)",
  },
}
