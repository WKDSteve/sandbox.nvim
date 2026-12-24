-- A devcontainer against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on the PATH): attach opens its
-- shell in the mounted project, a file made there is on the host; the conflict check in front of a build and lazygit
-- through gitsuite.nvim (a stand-in with its two functions, counting real conflict markers); what the files of a
-- project can and cannot decide: .sandboxrc picks the engine, an image that is an option is refused.
return {
  id = "sandbox.engine-devcontainer",
  feature = "sandbox.devcontainer",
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
        _G.name = "sandbox-devcontainer-my_proj_100_"
        vim.fn.chdir(_G.work)]],
      note = "a project that pins podman, with an unresolved conflict in a file",
    },
    { keys = ":checkhealth sandbox<CR>", timeout = 30000 },
    { wait = [[_G.text():find("devcontainer builds skip the merge-conflict preflight", 1, true) ~= nil]] },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox devcontainer lazygit<CR>" },
    { wait = [[_G.on_screen("gitsuite.nvim is not installed")]] },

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
    { wait = [[_G.noted("Devcontainer ready")]] },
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

    { lua = [[_G.write(_G.json, { '{ "image": "--help" }' }); _G.clear()]], note = "an image that is an option" },
    { keys = ":Sandbox devcontainer build<CR>" },
    { wait = [[_G.noted("image must not start with '-'")]] },
    { expect = [[_G.did({})]], note = "nothing run" },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.root))]] },
  },
  manual = {
    "with the real gitsuite.nvim and insights.nvim: the count of the conflict check, lazygit's own window",
  },
}
