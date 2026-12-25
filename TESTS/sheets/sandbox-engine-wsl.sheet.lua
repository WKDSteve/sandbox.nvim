-- WSL distros against a `wsl` that remembers and answers as wsl.exe does, in UTF-16 with CR LF
-- (TESTS/sheets/_engine.lua, a stand-in on the PATH; no WSL is involved): the list shows what start, stop,
-- set-default and import changed, an error is readable, and shutdown asks first.
return {
  id = "sandbox.engine-wsl",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: the WSL list follows start, stop, set-default, export and import; shutdown asks first",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = {
    { lua = [[vim.fn.has("win32") == 0]], reason = "the wsl with a memory is an sh script" },
    { lua = [[vim.fn.executable("iconv") == 1]], reason = "iconv writes the UTF-16" },
  },
  limits = { wait = 10000 },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
        require("sandbox.bindings.usrcmds").setup() -- the wsl routes are there when wsl is, as at a start
        _G.set("wsl", "c/Ubuntu", "Running|2")
        _G.set("wsl", "c/Debian", "Stopped|2")
        _G.set("wsl", "default", "Ubuntu")
        _G.work = _G.tempdir()
        ---The words of the row of distro `name` in the list as drawn.
        function _G.distro(name)
          vim.cmd("silent! only")
          -- The list of an earlier call goes first: it has the same name and would be read as the answer to
          -- this one while wsl is still at work.
          for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_get_name(b):find("wsl-list", 1, true) then
              vim.api.nvim_buf_delete(b, { force = true })
            end
          end
          vim.cmd("Sandbox wsl list")
          vim.wait(10000, function() return vim.api.nvim_buf_get_name(0):find("wsl-list", 1, true) ~= nil end, 10)
          for _, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
            local w = vim.split(l, "%s+", { trimempty = true })
            if w[1] == name then return table.concat(w, " ") end
          end
          return ""
        end]],
    },
    { keys = ":Sandbox wsl list<CR>" },
    { wait = [[_G.on_screen("Ubuntu") and _G.on_screen("Debian")]] },
    { expect = [[_G.distro("Ubuntu") == "Ubuntu Running *" and _G.distro("Debian") == "Debian Stopped"]] },
    { lua = "_G.clear()" },
    { keys = ":Sandbox wsl start Debian<CR>" },
    { wait = [[_G.noted("WSL distro started: Debian")]] },
    { expect = [[_G.distro("Debian") == "Debian Running"]] },
    { keys = ":Sandbox wsl set-default Debian<CR>" },
    { wait = [[_G.noted("Default WSL distro set to: Debian")]] },
    { expect = [[_G.distro("Debian") == "Debian Running *" and _G.distro("Ubuntu") == "Ubuntu Running"]] },
    { keys = ":Sandbox wsl stop Ubuntu<CR>" },
    { wait = [[_G.noted("WSL distro terminated: Ubuntu")]] },
    { expect = [[_G.distro("Ubuntu") == "Ubuntu Stopped"]] },
    { keys = ":Sandbox wsl stop Nope<CR>" },
    { wait = [[_G.on_screen("There is no distribution")]], note = "the UTF-16 error is readable" },

    { lua = [[vim.cmd.cd(_G.work)]] },
    { keys = [[:Sandbox wsl export Debian "./my 100% -d.tar"<CR>]] },
    { wait = [[vim.uv.fs_stat(_G.work .. "/my 100% -d.tar") ~= nil]] },
    { keys = [[:Sandbox wsl import Copy ./copy "./my 100% -d.tar"<CR>]] },
    { wait = [[_G.noted("WSL distro imported: Copy")]] },
    { expect = [[_G.distro("Copy") == "Copy Stopped"]], note = "the new distro is in the list" },

    { lua = "_G.clear()" },
    { keys = ":Sandbox wsl shutdown-all<CR>" },
    { wait = [[_G.asked() and _G.on_screen("Shut down WSL and all running distros?")]] },
    { keys = "n" },
    { wait = "not _G.asked()" },
    { keys = ":Sandbox wsl shutdown-all<CR>" },
    { wait = "_G.asked()" },
    { keys = "<Esc>" },
    { wait = "not _G.asked()" },
    { lua = "vim.wait(150)" },
    { expect = "_G.did({})", note = "n and <Esc>: the distros keep running" },
    { keys = ":Sandbox wsl shutdown-all<CR>" },
    { wait = "_G.asked()" },
    { keys = "y" },
    { wait = [[_G.noted("WSL shut down")]] },
    { expect = [[_G.did({ { "wsl", "--shutdown" } }) and _G.distro("Debian") == "Debian Stopped *"]] },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.root))]] },
  },
}
