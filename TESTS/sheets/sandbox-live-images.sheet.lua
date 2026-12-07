-- Against a real Podman engine, section 4 (task sandbox.nvim/manual-checklist-run;
-- ALL/manual-test-checklists/sandbox.md): build streams into a terminal and makes a real image, t in the image
-- list adds a second tag, history shows the real layers, save/remove/load make the image really go and come back,
-- and remove asks nothing with confirm_destructive = false (TESTS/sheets/_real.lua). Prune has no sheet: it acts
-- on the whole engine. TESTS/sheets/_live.lua: no pull, everything sbx-test* is removed. No `feature`: it runs only
-- where Podman runs.
return {
  id = "sandbox.live-images",
  title = "sandbox.nvim (real podman): build, tag from the list, history, save, remove and load a real image",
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
      _G.work = _G.tempdir()
      vim.fn.writefile({ "FROM " .. _G.BASE, "RUN echo sbx-layer > /sbx-built" }, _G.work .. "/Dockerfile")
      vim.cmd.cd(_G.work)]],
      timeout = 120000,
      note = "cwd is a folder with a two-line Dockerfile",
    },
    { keys = ":Sandbox engine set podman<CR>" },
    { keys = ":Sandbox image build sbx-test-img:latest .<CR>" },
    { wait = [[vim.bo.buftype == "terminal"]], timeout = 30000, note = "the build streams into a terminal" },
    {
      wait = [[_G.exists("image", "sbx-test-img:latest")]],
      timeout = 300000,
      note = "a real image",
    },
    {
      wait = [[_G.terminals():find("STEP 2/2", 1, true) ~= nil]],
      timeout = 30000,
      note = "the build log itself, not a summary",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox image list<CR>" },
    { wait = [[_G.bufname() == "sandbox.nvim://images" and _G.row("sbx-test-img") ~= nil]], timeout = 60000 },
    { lua = [[_G.go("sbx-test-img")]] },
    { input = "t", note = "tag the image under the cursor" },
    { wait = [[_G.asks("as:")]] },
    { input = "sbx-test-img:second<CR>" },
    { wait = [[_G.exists("image", "sbx-test-img:second")]], timeout = 60000 },
    { lua = [[vim.cmd("stopinsert")]] },
    { wait = [[_G.bufname() == "sandbox.nvim://images"]] },
    { keys = "R" },
    {
      wait = [[(function()
        local latest, second = false, false
        for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
          if line:find("sbx-test-img", 1, true) then
            latest = latest or line:find("latest", 1, true) ~= nil
            second = second or line:find("second", 1, true) ~= nil
          end
        end
        return latest and second
      end)()]],
      timeout = 60000,
      note = "the list shows both tags",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox image history sbx-test-img:latest<CR>" },
    {
      wait = [[_G.buftext("image-history/sbx-test-img:latest"):find("sbx-layer", 1, true) ~= nil]],
      timeout = 60000,
      note = "the real layer of the RUN line",
    },
    { lua = [[_G.fresh()]] },
    { keys = ":Sandbox image save sbx-test-img:latest ./sbx-test.tar<CR>" },
    { wait = [[_G.noted("Image saved: sbx-test-img:latest")]], timeout = 120000 },
    { expect = [[vim.fn.getfsize(_G.work .. "/sbx-test.tar") > 1000000]], note = "a real archive" },
    { keys = ":Sandbox image remove sbx-test-img:second<CR>" },
    { keys = ":Sandbox image remove sbx-test-img:latest<CR>", note = "no question (confirm_destructive = false)" },
    {
      wait = [[not _G.exists("image", "sbx-test-img:latest") and not _G.exists("image", "sbx-test-img:second")]],
      timeout = 60000,
      note = "really gone",
    },
    { keys = ":Sandbox image load ./sbx-test.tar<CR>" },
    { wait = [[_G.noted("Image loaded from: ./sbx-test.tar")]], timeout = 120000 },
    { expect = [[_G.exists("image", "sbx-test-img:latest")]], note = "really back" },
    { lua = [[_G.fresh(); vim.cmd.cd(_G.root); _G.cleanup()]], timeout = 120000 },
  },
}
