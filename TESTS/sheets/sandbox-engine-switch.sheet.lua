-- Two engines with a memory of their own (TESTS/sheets/_engine.lua, stand-ins on the PATH): detection passes over a
-- podman that does not answer, the list shows the containers of the engine that was set, and a list left over from the
-- other engine removes nothing. The environment of the editor (DOCKER_HOST) reaches the engine.
return {
  id = "sandbox.engine-switch",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: a stopped podman is passed over, a list of the other engine removes nothing",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
        vim.g.sandbox_engine = nil
        vim.env.DOCKER_HOST = "tcp://box.example.test:2376"
        _G.container("docker", "in-docker", "running")
        _G.container("docker", "data", "exited")
        _G.container("podman", "in-podman", "running")
        _G.container("podman", "data", "exited")
        _G.set("podman", "stopped", "1")]],
      note = "podman's machine is stopped, docker runs",
    },
    { keys = ":Sandbox container list<CR>" },
    { wait = [[_G.on_screen("[running] in-docker (")]], note = "podman comes first but does not answer" },
    { keys = ":Sandbox engine get<CR>" },
    { wait = [[_G.on_screen("Active engine: docker (detected)")]] },
    {
      expect = [[(function()
        local c = _G.calls()
        return c[#c].program == "docker" and c[#c].env.DOCKER_HOST == "tcp://box.example.test:2376"
      end)()]],
      note = "the engine is started with the editor's DOCKER_HOST",
    },

    { lua = [[_G.set("podman", "stopped", nil)]] },
    { keys = ":Sandbox engine reset<CR>", note = "both answer now; reset asks them again" },
    { keys = ":Sandbox engine get<CR>" },
    { wait = [[_G.on_screen("Active engine: podman (detected)")]], note = "podman wins" },
    { keys = ":Sandbox container list<CR>" },
    { wait = [[_G.on_screen("[running] in-podman (")]] },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox engine set podman<CR>" },
    { keys = ":Sandbox container list<CR>" },
    { wait = [[_G.on_screen("[running] in-podman (")]] },
    { expect = [[not _G.on_screen("in-docker")]], note = "only the other engine's containers" },

    {
      lua = [[_G.work = _G.tempdir()
        _G.write(_G.work .. "/.sandboxrc", { "engine=docker" })
        vim.g.sandbox_engine = nil
        _G.go("data")
        vim.cmd.cd(_G.work)
        _G.clear()]],
      note = "into a project that pins docker, the list of podman still open; both have a container `data`",
    },
    { keys = "D" },
    { wait = [[_G.noted("This list is from podman, the active engine is docker")]] },
    { expect = [[not _G.asked() and _G.did({})]], note = "not even a question" },
    { keys = "VD" },
    { lua = "vim.wait(200)" },
    { expect = [[not _G.asked() and _G.did({})]], note = "nor from a selection" },
    { keys = "R" },
    { wait = [[_G.on_screen("[running] in-docker (")]] },
    { lua = [[_G.go("data"); _G.clear()]] },
    { keys = "D" },
    { wait = "_G.asked()" },
    { keys = "y" },
    { wait = [[_G.is("docker", "data") == ""]] },
    { expect = [[_G.is("podman", "data") == "exited" and _G.did({ { "docker", "rm", _G.id("data") } })]] },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.root))]] },
  },
}
