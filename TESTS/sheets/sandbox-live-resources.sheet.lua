-- Against a real Podman engine, section 5 (task sandbox.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/sandbox.md): volume and network create, both list views show the real resource, i
-- inspects it with the engine's metadata, connect and disconnect really attach and detach the network, D removes
-- it. Prune has no sheet: it acts on the whole engine. TESTS/sheets/_live.lua: no pull, everything sbx-test* is
-- removed. No `feature`: it runs only where Podman runs.
return {
  id = "sandbox.live-resources",
  title = "sandbox.nvim (real podman): volumes and networks, their lists, inspect, connect, disconnect, remove",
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
      -- On the bridge network: rootless podman 5 starts a container with pasta, which cannot be connected.
      _G.pm_ok({
        "run", "-d", "--network", "podman", "--stop-timeout", "1", "--name", "sbx-test-net-c", _G.BASE, "sleep", "600",
      })
      _G.networks_of = function(name)
        local format = "{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}"
        return _G.pm_ok({ "container", "inspect", "--format", format, name })
      end]],
      timeout = 180000,
      note = "a running container to connect",
    },
    { keys = ":Sandbox engine set podman<CR>" },
    { keys = ":Sandbox volume create sbx-test-vol<CR>" },
    { wait = [[_G.exists("volume", "sbx-test-vol")]], timeout = 60000 },
    { keys = ":Sandbox volume list<CR>" },
    { wait = [[_G.bufname() == "sandbox.nvim://volume-list" and _G.row("sbx-test-vol") ~= nil]], timeout = 60000 },
    { lua = [[_G.go("sbx-test-vol")]] },
    { keys = "i" },
    {
      wait = [[_G.text():find("sbx-test-vol", 1, true) ~= nil and _G.text():find("Mountpoint", 1, true) ~= nil]],
      timeout = 60000,
      note = "the engine's real metadata (its mount point)",
    },
    { keys = "q" },
    { wait = [[_G.bufname() == "sandbox.nvim://volume-list"]] },
    { lua = [[_G.go("sbx-test-vol")]] },
    { keys = "D", note = "remove (no question: confirm_destructive = false)" },
    { wait = [[not _G.exists("volume", "sbx-test-vol")]], timeout = 60000 },
    { keys = "R" },
    { wait = [[_G.row("sbx-test-vol") == nil]], timeout = 60000, note = "gone from the list too" },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox network create sbx-test-net<CR>" },
    { wait = [[_G.exists("network", "sbx-test-net")]], timeout = 60000 },
    { keys = ":Sandbox network list<CR>" },
    {
      wait = [[_G.bufname() == "sandbox.nvim://network-list" and _G.row("sbx-test-net") ~= nil]],
      timeout = 60000,
      note = "the row carries the network's name (podman's own JSON keys)",
    },
    { lua = [[_G.go("sbx-test-net")]] },
    { keys = "i" },
    {
      wait = [[_G.text():find("sbx-test-net", 1, true) ~= nil and _G.text():find("subnet", 1, true) ~= nil]],
      timeout = 60000,
      note = "the engine's real metadata (its subnet)",
    },
    { keys = "q" },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox network connect sbx-test-net sbx-test-net-c<CR>" },
    { wait = [[_G.networks_of("sbx-test-net-c"):find("sbx-test-net", 1, true) ~= nil]], timeout = 60000 },
    { keys = ":Sandbox network disconnect sbx-test-net sbx-test-net-c<CR>" },
    {
      wait = [[_G.networks_of("sbx-test-net-c"):find("sbx-test-net", 1, true) == nil]],
      timeout = 60000,
      note = "really detached",
    },
    { keys = ":Sandbox network list<CR>" },
    { wait = [[_G.row("sbx-test-net") ~= nil]], timeout = 60000 },
    { lua = [[_G.go("sbx-test-net")]] },
    { keys = "D" },
    { wait = [[not _G.exists("network", "sbx-test-net")]], timeout = 60000 },
    { lua = [[_G.fresh(); _G.cleanup()]], timeout = 120000 },
  },
}
