-- Against a real Podman engine, sections 6 and 12 (task sandbox.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/sandbox.md): compose up starts the service of the compose file in cwd for real, the
-- statusline component counts the engine's real containers, compose down stops and removes them. The compose file
-- names its project sbx-test-compose and never pulls. TESTS/sheets/_live.lua: everything sbx-test* is removed. No
-- `feature`: it runs only where Podman and `podman compose` run.
return {
  id = "sandbox.live-compose",
  title = "sandbox.nvim (real podman): compose up, statusline count, logs with their lines, down",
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
    {
      lua = [[vim.system({ "podman", "compose", "version" }):wait(60000).code == 0]],
      reason = "podman compose with a compose provider (docker-compose or podman-compose)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_live.lua")
      _G.work = _G.tempdir()
      vim.fn.writefile({
        "name: sbx-test-compose",
        "services:",
        "  web:",
        "    image: docker.io/library/ubuntu:24.04",
        "    pull_policy: never",
        "    stop_signal: SIGKILL",
        "    command: sh -c 'echo sbx-line-one; sleep 4; echo sbx-line-two; sleep 600'",
      }, _G.work .. "/compose.yml")
      vim.cmd.cd(_G.work)
      _G.project = function()
        return vim.split(
          _G.pm_ok({ "ps", "-a", "--filter", "name=^sbx-test-compose", "--format", "{{.Names}} {{.State}}" }),
          "\n",
          { trimempty = true }
        )
      end
      _G.counts = function()
        local all = vim.split(_G.pm_ok({ "ps", "-a", "--format", "{{.State}}" }), "\n", { trimempty = true })
        local running = 0
        for _, s in ipairs(all) do
          if s == "running" then
            running = running + 1
          end
        end
        return ("podman (%d/%d)"):format(running, #all)
      end]],
      timeout = 120000,
      note = "cwd holds a compose file with one service",
    },
    { keys = ":Sandbox engine set podman<CR>" },
    { keys = ":Sandbox compose up<CR>" },
    { wait = [[_G.noted("Compose project started")]], timeout = 300000 },
    {
      expect = [[#_G.project() == 1 and _G.project()[1]:find("web", 1, true)
        and _G.project()[1]:find("running", 1, true)]],
      note = "the web service really runs",
    },
    {
      wait = [[require("sandbox.statusline").status() == _G.counts()]],
      timeout = 30000,
      note = "the statusline counts the engine's real containers (running/total)",
    },
    { keys = ":Sandbox compose logs<CR>" },
    {
      wait = [[_G.text():find("sbx-line-one", 1, true) and _G.text():find("-- end of logs --", 1, true)]],
      timeout = 60000,
      note = "logs: the service's lines, then the end is said",
    },
    { lua = "_G.fresh()" },
    { keys = ":Sandbox compose logs-follow<CR>" },
    {
      wait = [[_G.text():find("sbx-line-two", 1, true) and not _G.text():find("process exited", 1, true)]],
      timeout = 60000,
      note = "logs-follow: the lines are there while the process still runs",
    },
    { keys = "q", note = "q stops it and closes the buffer" },
    { wait = [[vim.fn.bufnr("sandbox.nvim://logs/compose-logs") == -1]] },
    { keys = ":Sandbox compose down<CR>" },
    { wait = [[_G.noted("Compose project stopped")]], timeout = 300000 },
    { expect = [[#_G.project() == 0]], note = "stopped and removed, not just stopped" },
    { lua = [[_G.fresh(); vim.cmd.cd(_G.root); _G.cleanup()]], timeout = 120000 },
  },
  manual = { "the progress of compose up in the statusline (progress_style = statusline) on a real screen" },
}
