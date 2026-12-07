-- Against a real Podman engine, section 1 (task sandbox.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/sandbox.md): the container list shows a running, a stopped and a paused sbx-test
-- container with the status color of their real state, and the row keys stop, start, inspect, show the logs of and
-- open a shell in the container under the cursor. TESTS/sheets/_live.lua: no pull, everything sbx-test* is removed.
-- No `feature`: it runs only where Podman runs.
return {
  id = "sandbox.live-list",
  title = "sandbox.nvim (real podman): the container list colors real states, its keys act on the row's container",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 160 } },
  requires = {
    {
      lua = [[vim.fn.executable("podman") == 1 and vim.system({ "podman", "info" }):wait(60000).code == 0]],
      reason = "a running Podman engine (podman machine start)",
    },
    {
      lua = [[vim.system({ "podman", "image", "exists", "docker.io/library/ubuntu:24.04" }):wait(60000).code == 0]],
      reason = "the image docker.io/library/ubuntu:24.04, already pulled (a sheet never pulls)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_live.lua")
      local function run(name, cmd)
        _G.pm_ok({ "run", "-d", "--stop-timeout", "1", "--name", name, _G.BASE, "sh", "-c", cmd })
      end
      run("sbx-test-a", "echo sbx-hello-from-a; sleep 600")
      _G.pm_ok({ "run", "--name", "sbx-test-b", _G.BASE, "true" })
      run("sbx-test-c", "sleep 600")
      _G.pm_ok({ "pause", "sbx-test-c" })]],
      timeout = 180000,
      note = "sbx-test-a running, sbx-test-b exited, sbx-test-c paused",
    },
    { keys = ":Sandbox engine set podman<CR>" },
    { keys = ":Sandbox container list<CR>" },
    {
      wait = [[_G.bufname() == "sandbox.nvim://container-list" and _G.row("sbx-test-c") ~= nil]],
      timeout = 60000,
    },
    {
      expect = [[_G.status_hl("sbx-test-a") == "SandboxStatusRunning"
        and _G.status_hl("sbx-test-b") == "SandboxStatusStopped"
        and _G.status_hl("sbx-test-c") == "SandboxStatusPaused"]],
      note = "the status colors follow the real states",
    },
    { lua = [[_G.go("sbx-test-a")]] },
    { keys = "x", note = "stop the container under the cursor" },
    { wait = [[_G.state("sbx-test-a") == "exited"]], timeout = 60000 },
    { wait = [[_G.bufname() == "sandbox.nvim://container-list"]] },
    { keys = "R", note = "refresh" },
    { wait = [[_G.status_hl("sbx-test-a") == "SandboxStatusStopped"]], timeout = 60000 },
    { lua = [[_G.go("sbx-test-a")]] },
    { keys = "s", note = "start it again" },
    { wait = [[_G.state("sbx-test-a") == "running"]], timeout = 60000 },
    { keys = "R" },
    { wait = [[_G.status_hl("sbx-test-a") == "SandboxStatusRunning"]], timeout = 60000 },
    {
      expect = [[_G.state("sbx-test-b") == "exited" and _G.state("sbx-test-c") == "paused"]],
      note = "the other rows were not touched",
    },
    { lua = [[_G.go("sbx-test-a")]] },
    { keys = "i", note = "inspect" },
    {
      wait = [[_G.text():find("sbx-test-a", 1, true) ~= nil and _G.text():find("ubuntu:24.04", 1, true) ~= nil]],
      timeout = 60000,
      note = "the engine's real metadata of that container",
    },
    { keys = "q" },
    { wait = [[_G.bufname() == "sandbox.nvim://container-list"]] },
    { lua = [[_G.go("sbx-test-a")]] },
    { keys = "l", note = "logs" },
    { wait = [[_G.text():find("sbx-hello-from-a", 1, true) ~= nil]], timeout = 60000, note = "its real output" },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container list<CR>" },
    { wait = [[_G.row("sbx-test-a") ~= nil]], timeout = 60000 },
    { lua = [[_G.go("sbx-test-a")]] },
    { keys = "e", note = "a shell in it" },
    { wait = [[vim.bo.buftype == "terminal"]], timeout = 30000 },
    { lua = [[vim.fn.chansend(vim.bo.channel, "echo sbx-$((6*7)) $(hostname)\r")]] },
    {
      wait = [[_G.terminals():find("sbx-42", 1, true) ~= nil]],
      timeout = 60000,
      note = "the shell runs inside the container",
    },
    { lua = [[_G.fresh(); _G.cleanup()]], timeout = 120000 },
  },
  manual = {
    "judge the colors of the status prefixes on a real screen (green running, red stopped, yellow paused)",
  },
}
