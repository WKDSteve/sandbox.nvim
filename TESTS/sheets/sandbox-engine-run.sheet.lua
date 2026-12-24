-- From the run wizard to the shell, against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on the
-- PATH): a container the wizard started is in the list, its shell starts where workdir= says, a file copied in and out
-- again keeps its content, and run_once hands its lines over while it runs and leaves no container behind.
return {
  id = "sandbox.engine-run",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: a container from the wizard is listed, entered, copied to; run_once leaves nothing",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
        _G.work = _G.tempdir() .. "/a b 50%"
        _G.write(_G.work .. "/-in 100%.txt", { "real", "content %s" })
        vim.fn.chdir(_G.work)]],
    },
    { input = ":Sandbox container run<CR>" },
    { wait = [[_G.asked() and _G.on_screen("Image (e.g.")]] },
    { input = "<Esc>", note = "<Esc> at the image: nothing starts" },
    { wait = [[_G.noted("Aborted")]] },
    { expect = "_G.did({})" },
    { lua = [[vim.cmd("stopinsert")]] },
    { wait = "not _G.asked()" },
    { input = ":Sandbox container run<CR>" },
    { wait = [[_G.asked() and _G.on_screen("Image (e.g.")]] },
    { input = "alpine:3<CR>" },
    { wait = [[_G.on_screen("Container name")]] },
    { input = "box<CR>" },
    { wait = [[_G.on_screen("Port mappings")]] },
    { input = "8080:80, 443:443<CR>" },
    { wait = [[_G.on_screen("Volume mounts")]] },
    { input = "<CR>" },
    { wait = [[_G.on_screen("Env vars")]] },
    { input = "MSG=50% of it,B=2<CR>" },
    { wait = [[_G.noted("Container started: ")]] },
    {
      expect = [[_G.did({ { "docker", "run", "-d", "--name", "box", "-p", "8080:80", "-p", "443:443",
        "-e", "MSG=50% of it", "-e", "B=2", "alpine:3" } })]],
    },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox container list<CR>" },
    { wait = [[_G.on_screen("[running] box (")]], note = "the new container is in the list" },

    { lua = "_G.fresh()" },
    { keys = ":Sandbox container exec box workdir=/tmp<CR>" },
    { wait = [[_G.on_screen("inside box at /tmp") and vim.fn.mode() == "t"]] },
    { input = "basename $(pwd); echo typed > note.txt<CR>" },
    {
      wait = [[vim.uv.fs_stat(_G.state .. "/docker/root/box/tmp/note.txt") ~= nil]],
      note = "what is typed runs there",
    },
    { expect = [[_G.did({ { "docker", "exec", "-it", "-w", "/tmp", "box", "sh" } })]] },
    { input = "exit<CR>" },
    { lua = "vim.wait(300); _G.fresh()" },

    { keys = [[:Sandbox container cp "./-in 100%.txt" "box:/tmp/x 1%.txt"<CR>]] },
    { wait = [[_G.noted("-> box:/tmp/x 1%.txt")]] },
    { keys = [[:Sandbox container cp "box:/tmp/x 1%.txt" "./back.txt"<CR>]] },
    { wait = [[_G.noted("-> ./back.txt")]] },
    { expect = [[vim.deep_equal(vim.fn.readfile(_G.work .. "/back.txt"), { "real", "content %s" })]] },
    {
      expect = [[_G.did({ { "docker", "cp", "./-in 100%.txt", "box:/tmp/x 1%.txt" },
        { "docker", "cp", "box:/tmp/x 1%.txt", "./back.txt" } })]],
      note = "names with a minus, a blank and a percent sign arrive as they are",
    },

    {
      lua = [[_G.lines = {}
        _G.handle = require("sandbox.util.run_once").run("docker", {
          image = "alpine", command = { "sh", "-c", "echo one; sleep 1; echo two" },
        }, function(_, line) _G.lines[#_G.lines + 1] = line end, function(r) _G.result = r end)]],
    },
    { wait = [[_G.lines[1] == "one"]] },
    { expect = [[_G.lines[2] == nil and _G.result == nil]], note = "the first line is there while the command runs" },
    { wait = [[_G.result ~= nil]] },
    { expect = [[_G.lines[2] == "two" and _G.result.code == 0]] },
    {
      expect = [[(function()
        for name in vim.fs.dir(_G.state .. "/docker/c") do
          if name ~= "box" then error("left behind: " .. name, 0) end
        end
        return true
      end)()]],
      note = "no sandbox-once container is left",
    },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.root))]] },
  },
}
