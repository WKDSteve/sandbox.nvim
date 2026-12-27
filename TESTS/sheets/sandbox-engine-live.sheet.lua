-- What is seen while the engine works, against the stand-in of TESTS/sheets/_engine.lua: the progress of a pull in the
-- statusline, the output of `--buffer` line by line, the names of the terminal buffers and what a second call does to
-- them, logs-follow whose process ends with q, and a cancelled run_once that leaves no container.
return {
  id = "sandbox.engine-live",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: output and progress show while the engine works, what is stopped leaves nothing behind",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
        _G.container("docker", "web", "running")
        require("sandbox.config").options.progress_style = "statusline"
        function _G.bar()
          return table.concat(require("lib.nvim.progress.styles.statusline").active(), " ")
        end
        vim.o.laststatus = 3
        vim.o.statusline = "[%{v:lua.bar()}]"
        ---Whether the statusline as drawn holds `part`.
        function _G.bar_shows(part)
          vim.cmd("redrawstatus")
          return _G.on_screen(part)
        end
        local buf_name = dofile(_G.root .. "/TESTS/sandbox/helpers/buf_name.lua")
        ---The buffers whose name starts with `name`, sorted: the names as the plugin gave them.
        function _G.buffers(name)
          local out = {}
          for _, b in ipairs(vim.api.nvim_list_bufs()) do
            local given = buf_name.of(b)
            if vim.startswith(given, name) then out[#out + 1] = given end
          end
          table.sort(out)
          return out
        end
        ---Whether the process whose id the stand-in wrote for `logs -f` runs.
        function _G.following()
          local path = _G.state .. "/docker/follow.pid"
          local pid = vim.fn.filereadable(path) == 1 and tonumber(vim.fn.readfile(path)[1])
          return pid and vim.uv.kill(pid, 0) == 0 or false
        end
        ---The names of the containers docker has, sorted.
        function _G.names()
          local out = {}
          for name in vim.fs.dir(_G.state .. "/docker/c") do out[#out + 1] = name end
          table.sort(out)
          return out
        end
        _G.set("docker", "slow", "2")]],
      note = "a slow engine, the progress in the statusline",
    },

    { keys = ":Sandbox image pull alpine<CR>" },
    { wait = [[_G.bar_shows("docker pull")]], timeout = 1500, note = "the pull is in the statusline" },
    { expect = [[not _G.noted("ulled")]], note = "while it runs" },
    { wait = [[_G.noted("ulled")]] },
    { wait = [[_G.bar_shows("[]")]], note = "done: the progress is gone" },

    { keys = ":Sandbox image pull busybox --buffer<CR>" },
    {
      wait = [[_G.on_screen("Pulling from library/busybox")]],
      timeout = 1500,
      note = "--buffer: the first line at once",
    },
    { expect = [[not _G.on_screen("Downloaded newer image")]], note = "the rest is still to come" },
    { wait = [[_G.on_screen("Downloaded newer image")]] },
    { expect = [[vim.deep_equal(_G.buffers("sandbox.nvim://term/"), { "sandbox.nvim://term/pull/busybox" })]] },
    { lua = [[_G.set("docker", "slow", nil); _G.fresh()]] },

    { keys = ":Sandbox container start web --buffer<CR>" },
    { wait = [[#_G.buffers("sandbox.nvim://term/start/web") == 1]] },
    { lua = [[_G.first = vim.api.nvim_get_current_buf(); vim.wait(300); vim.cmd("stopinsert")]] },
    { wait = [[vim.fn.mode() ~= "t"]] },
    { keys = ":Sandbox container start web --buffer<CR>" },
    { wait = [[vim.api.nvim_get_current_buf() ~= _G.first and vim.bo.buftype == "terminal"]] },
    {
      expect = [[vim.deep_equal(_G.buffers("sandbox.nvim://term/"), { "sandbox.nvim://term/start/web" })
        and not vim.api.nvim_buf_is_valid(_G.first)]],
      note = "a second call replaces the buffer",
    },
    { lua = [[vim.wait(300); _G.fresh()]] },

    { keys = ":Sandbox container exec web<CR>" },
    { wait = [[_G.on_screen("inside web at /")]] },
    { expect = [[vim.deep_equal(_G.buffers("sandbox.nvim://exec/"), { "sandbox.nvim://exec/web" })]] },
    { lua = [[vim.wait(200); vim.cmd("stopinsert")]] },
    { wait = [[vim.fn.mode() ~= "t"]] },
    { keys = ":Sandbox container exec web<CR>" },
    {
      wait = [[vim.deep_equal(_G.buffers("sandbox.nvim://exec/"),
        { "sandbox.nvim://exec/web", "sandbox.nvim://exec/web (2)" })]],
      note = "a second shell stands beside the open one: replacing it would end what runs there",
    },
    { lua = [[vim.wait(300); _G.fresh()]] },

    { keys = ":Sandbox container logs-follow web<CR>" },
    { wait = [[_G.on_screen("tick 1") and _G.following()]] },
    { wait = [[_G.on_screen("tick 3")]], note = "new lines come in by themselves" },
    { keys = "q" },
    { wait = [[not _G.following()]], note = "q ends the process" },
    { expect = [[not _G.on_screen("tick")]], note = "and closes the view" },

    {
      lua = [[_G.once = function(opts)
          _G.line, _G.result = nil, nil
          opts.image, opts.command = "alpine", { "sh", "-c", "echo up; exec sleep 30" }
          _G.handle = require("sandbox.util.run_once").run("docker", opts,
            function(_, line) _G.line = line end, function(r) _G.result = r end)
        end
        _G.once({})]],
      note = "a headless run that would last 30 seconds",
    },
    { wait = [[_G.line == "up" and #_G.names() == 2]], note = "it runs, in a container of its own" },
    { lua = [[_G.handle.cancel()]] },
    { wait = [[_G.result ~= nil and _G.result.cancelled]] },
    { wait = [[vim.deep_equal(_G.names(), { "web" })]], note = "cancelled: no container is left" },
    { lua = [[_G.once({ timeout_ms = 1500 })]] },
    { wait = [[_G.line == "up" and #_G.names() == 2]] },
    { wait = [[_G.result ~= nil and _G.result.timed_out]] },
    { wait = [[vim.deep_equal(_G.names(), { "web" })]], note = "nor after a timeout" },
    { lua = "vim.wait(300)" },
    { expect = [[vim.deep_equal(_G.names(), { "web" })]] },
  },
}
