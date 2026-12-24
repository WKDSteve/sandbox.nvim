-- A devcontainer against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on the PATH): attach opens its
-- shell in the mounted project, a file made there is on the host; the conflict check in front of a build and lazygit
-- through gitsuite.nvim (a stand-in with its two functions, counting real conflict markers); what the files of a
-- project can and cannot decide: .sandboxrc picks the engine, an image that is an option is refused.
return {
  id = "sandbox.engine-devcontainer",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: devcontainer attach lands in the project, a merge conflict stops the build",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
        vim.g.sandbox_engine = nil
        _G.work = _G.tempdir() .. "/my proj 100%"
        _G.json = _G.work .. "/.devcontainer/devcontainer.json"
        _G.write(_G.json, { '{ "image": "alpine", "workspaceFolder": "/workspace" }' })
        _G.write(_G.work .. "/.sandboxrc", { "engine = podman" })
        _G.write(_G.work .. "/code.txt", { "<<<<<<< HEAD", "a", "=======", "b", ">>>>>>> other" })
        _G.of = require("sandbox.util.devcontainer_name").of
        _G.name = _G.of(_G.work)
        -- what was done, without the questions which container is the project's
        local acts = _G.acts
        function _G.acts()
          return vim.tbl_filter(function(c) return c.argv[1] ~= "inspect" end, acts())
        end
        vim.fn.chdir(_G.work)]],
      note = "a project that pins podman, with an unresolved conflict in a file",
    },
    { keys = ":checkhealth sandbox<CR>", timeout = 30000 },
    { wait = [[_G.text():find("devcontainer builds skip the merge-conflict preflight", 1, true) ~= nil]] },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox devcontainer lazygit<CR>" },
    { wait = [[_G.on_screen("gitsuite.nvim is not installed")]] },
    {
      lua = [[_G.plain = _G.tempdir() .. "/plain"
        _G.write(_G.plain .. "/.devcontainer.json", { '{ "image": "alpine" }' })
        _G.write(_G.plain .. "/.sandboxrc", { "engine = podman" })
        _G.write(_G.plain .. "/code.txt", { "<<<<<<< HEAD" })
        vim.cmd.cd(_G.plain)]],
      note = "without gitsuite.nvim nobody looks for conflicts",
    },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.is("podman", _G.of(_G.plain)) == "running"]], note = "the build goes on" },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.work))]] },

    {
      lua = [[local gitsuite = _G.tempdir()
        _G.write(gitsuite .. "/lua/gitsuite/features/conflict.lua", {
          "return { list = function(on_done)",
          "  local n = 0",
          "  for name, kind in vim.fs.dir('.') do",
          "    if kind == 'file' and vim.fn.readfile(name)[1]:find('^<<<<<<<') then n = n + 1 end",
          "  end",
          "  vim.schedule(function() on_done(n) end)",
          "end }",
        })
        _G.write(gitsuite .. "/lua/gitsuite/features/ui.lua", {
          "return { lazygit = function(dir) _G.lazygit_in = dir end }",
        })
        vim.opt.rtp:append(gitsuite)
        _G.clear()]],
      note = "gitsuite.nvim is there now",
    },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.on_screen("Devcontainer build aborted: 1 file with unresolved")]] },
    { lua = "vim.wait(200)" },
    { expect = [[_G.did({})]], note = "nothing pulled, nothing started" },
    { keys = ":Sandbox devcontainer lazygit<CR>" },
    { wait = [[_G.lazygit_in == _G.work]], note = "lazygit gets the folder on the host" },

    { lua = [[_G.write(_G.work .. "/code.txt", { "resolved" })]] },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.is("podman", _G.name) == "running"]] },
    {
      expect = [[_G.did({
        { "podman", "pull", "alpine" },
        { "podman", "run", "-d", "--name", _G.name, "-v", _G.work .. ":/workspace", "alpine", "sleep", "infinity" },
      })]],
      note = "with the engine .sandboxrc names, the folder as it is",
    },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox devcontainer attach<CR>" },
    { wait = [[_G.on_screen("inside " .. _G.name .. " at /workspace")]], note = "the shell starts in the project" },
    { wait = [[vim.fn.mode() == "t"]] },
    { input = "cat code.txt; echo from-inside > made.txt<CR>", note = "typed into the shell" },
    { wait = [[_G.on_screen("resolved")]], note = "the project's file is there" },
    { wait = [[vim.uv.fs_stat(_G.work .. "/made.txt") ~= nil]], note = "a file made inside is on the host" },
    { input = "exit<CR>" },
    { lua = "vim.wait(300); _G.fresh()" },

    { lua = [[_G.set("podman", "c/" .. _G.name, _G.id("x") .. "|exited|alpine||"); _G.clear()]] },
    { keys = ":Sandbox devcontainer build<CR>", note = "build again, the container is there and stopped" },
    { wait = [[_G.noted("this folder already has the container " .. _G.name)]] },
    { expect = [[_G.did({ { "podman", "start", _G.name } })]], note = "started; nothing pulled or built" },

    {
      lua = [[_G.set("podman", "c/" .. _G.name, nil)
        _G.write(_G.json, { '{ "image": "--help" }' }); _G.clear()]],
      note = "the container is gone; an image that is an option",
    },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.noted("image must not start with '-'")]] },
    { expect = [[_G.did({})]], note = "nothing run" },

    -- containers from before the name had the hash of the path
    {
      lua = [[vim.g.sandbox_engine = "docker"
        _G.base = _G.tempdir()
        for _, dir in ipairs({ "one", "two" }) do
          _G.write(_G.base .. "/" .. dir .. "/app/.devcontainer.json", { '{ "image": "alpine" }' })
        end
        _G.one, _G.two = _G.base .. "/one/app", _G.base .. "/two/app"
        _G.set("docker", "c/sandbox-devcontainer-app", "feed01|exited|alpine|" .. _G.one .. "|/workspaces/app")
        assert(vim.uv.fs_symlink(_G.one, _G.base .. "/link"))
        vim.cmd.cd(_G.base .. "/link")
        _G.fresh()]],
      note = "two projects in folders called app; the old container is of the first one, seen here through a link",
    },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.noted("this folder already has the container sandbox-devcontainer-app")]] },
    { expect = [[_G.did({ { "docker", "start", "sandbox-devcontainer-app" } })]], note = "started, not built again" },
    { keys = ":Sandbox devcontainer attach<CR>" },
    { wait = [[_G.on_screen("inside sandbox-devcontainer-app at /workspaces/app")]] },
    { wait = [[vim.fn.mode() == "t"]] },
    { input = "exit<CR>" },
    { lua = [[vim.wait(300); vim.cmd.cd(_G.two); _G.fresh()]], note = "the second project" },
    { keys = ":Sandbox devcontainer attach<CR>" },
    { wait = [[_G.on_screen("No such container")]], note = "not the shell of the first one" },
    { expect = [[_G.did({ { "docker", "exec", "-it", "-w", "/workspaces/app", _G.of(_G.two), "sh" } })]] },
    { lua = "vim.wait(300); _G.fresh()" },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.is("docker", _G.of(_G.two)) == "running"]] },
    {
      expect = [[_G.did({ { "docker", "pull", "alpine" }, { "docker", "run", "-d", "--name", _G.of(_G.two),
        "-v", _G.two .. ":/workspaces/app", "alpine", "sleep", "infinity" } })]],
    },
    { expect = [[_G.is("docker", "sandbox-devcontainer-app") == "running"]], note = "the old one is untouched" },
    {
      lua = [[_G.set("docker", "nomounts", "1"); vim.cmd.cd(_G.one); _G.fresh()]],
      note = "an engine that does not tell the mounts",
    },
    { keys = ":Sandbox devcontainer attach<CR>" },
    { wait = [[_G.noted("The mount of container sandbox-devcontainer-app cannot be read")]] },
    { lua = "vim.wait(200)" },
    { expect = [[_G.did({}) and _G.is("docker", "sandbox-devcontainer-app") == "running"]], note = "left alone" },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.root))]] },
  },
  manual = {
    "with the real gitsuite.nvim and insights.nvim: the count of the conflict check, lazygit's own window",
  },
}
