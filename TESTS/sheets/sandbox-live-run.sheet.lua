-- Against a real Podman engine, section 3 (task sandbox.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/sandbox.md): the run wizard starts a real container, exec opens a shell in workdir=,
-- exec-once shows the real listing, logs-follow streams new lines live and stops on q and on :bwipeout, top and
-- stats show real processes and numbers, cp copies a file both ways. TESTS/sheets/_live.lua: no pull, everything
-- sbx-test* is removed. No `feature`: it runs only where Podman runs.
return {
  id = "sandbox.live-run",
  title = "sandbox.nvim (real podman): run wizard, exec, exec-once, logs-follow, top, stats and cp on a real container",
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
      _G.build("sbx-test-img:latest", {
        "FROM " .. _G.BASE,
        "STOPSIGNAL SIGKILL",
        'CMD ["sh", "-c", "i=0; while true; do echo tick-$i; i=$((i+1)); sleep 1; done"]',
      })
      _G.work = _G.tempdir()
      vim.fn.writefile({ "sbx-from-the-host" }, _G.work .. "/in.txt")
      vim.cmd.cd(_G.work)]],
      timeout = 300000,
      note = "an image whose container prints a line a second; cwd is an empty folder of this run",
    },
    { keys = ":Sandbox engine set podman<CR>" },
    { input = ":Sandbox container run<CR>", note = "the run wizard" },
    { wait = [[_G.asks("Image")]] },
    { input = "sbx-test-img:latest<CR>" },
    { wait = [[_G.asks("Container name")]] },
    { input = "sbx-test-run<CR>" },
    { wait = [[_G.asks("Port mappings")]] },
    { input = "<CR>" },
    { wait = [[_G.asks("Volume mounts")]] },
    { input = "<CR>" },
    { wait = [[_G.asks("Env vars")]] },
    { input = "SBX_MARK=hello<CR>" },
    { wait = [[_G.state("sbx-test-run") == "running"]], timeout = 120000, note = "a real, running container" },
    {
      expect = [[_G.pm_ok({ "exec", "sbx-test-run", "printenv", "SBX_MARK" }) == "hello"]],
      note = "with the env var of the wizard",
    },
    { lua = [[vim.cmd("stopinsert"); _G.fresh()]] },
    { keys = ":Sandbox container exec sbx-test-run bash workdir=/tmp<CR>", note = "workdir= after the shell" },
    { wait = [[vim.bo.buftype == "terminal"]], timeout = 30000 },
    { lua = [[vim.fn.chansend(vim.bo.channel, "echo at-$(pwd)\r")]] },
    { wait = [[_G.terminals():find("at-/tmp", 1, true) ~= nil]], timeout = 60000, note = "the shell starts in /tmp" },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container exec-once sbx-test-run workdir=/etc ls -la<CR>" },
    {
      wait = [[_G.terminals():find("passwd", 1, true) ~= nil and _G.terminals():find("hostname", 1, true) ~= nil]],
      timeout = 60000,
      note = "the real listing of /etc",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container logs-follow sbx-test-run<CR>" },
    { wait = [[_G.bufname() == "sandbox.nvim://logs/sbx-test-run" and _G.text():find("tick%-%d") ~= nil]] },
    {
      lua = [[_G.last_tick = function()
        local n = -1
        for t in _G.buftext("sandbox.nvim://logs/sbx-test-run"):gmatch("tick%-(%d+)") do
          n = math.max(n, tonumber(t))
        end
        return n
      end
      _G.first = _G.last_tick()]],
    },
    {
      wait = [[_G.last_tick() >= _G.first + 2]],
      timeout = 30000,
      note = "new lines arrive without running the command again",
    },
    { keys = "q", note = "stop the follow" },
    { wait = [[_G.buftext("sandbox.nvim://logs/sbx-test-run") == ""]] },
    { keys = ":Sandbox container logs-follow sbx-test-run<CR>" },
    { wait = [[_G.bufname() == "sandbox.nvim://logs/sbx-test-run"]] },
    { keys = ":bwipeout<CR>", note = "the BufWipeout safety net" },
    { wait = [[_G.buftext("sandbox.nvim://logs/sbx-test-run") == ""]] },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container top sbx-test-run<CR>" },
    {
      wait = [[_G.buftext("top/sbx-test-run"):find("sleep", 1, true) ~= nil
        or _G.buftext("top/sbx-test-run"):find("sh -c", 1, true) ~= nil]],
      timeout = 60000,
      note = "the container's real processes",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container stats sbx-test-run<CR>" },
    {
      wait = [[_G.buftext("stats/sbx-test-run"):find("sbx%-test%-run") ~= nil
        and _G.buftext("stats/sbx-test-run"):find("%d+%.?%d*%s*[kKMG]i?B") ~= nil]],
      timeout = 60000,
      note = "real numbers: the memory in use",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox container cp in.txt sbx-test-run:/tmp/in.txt<CR>", note = "host -> container" },
    { wait = [[_G.noted("Copied: in.txt")]], timeout = 60000 },
    { expect = [[_G.pm_ok({ "exec", "sbx-test-run", "cat", "/tmp/in.txt" }) == "sbx-from-the-host"]] },
    { keys = ":Sandbox container cp sbx-test-run:/etc/hostname ./hostname.txt<CR>", note = "container -> host" },
    { wait = [[vim.fn.filereadable(_G.work .. "/hostname.txt") == 1]], timeout = 60000 },
    {
      expect = [[vim.fn.readfile(_G.work .. "/hostname.txt")[1] == _G.pm_ok({ "exec", "sbx-test-run", "hostname" })]],
      note = "the container's real hostname",
    },
    { lua = [[_G.fresh(); vim.cmd.cd(_G.root); _G.cleanup()]], timeout = 120000 },
  },
}
