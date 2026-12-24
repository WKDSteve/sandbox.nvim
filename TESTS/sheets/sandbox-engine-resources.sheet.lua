-- Images, volumes, networks and the registry against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on
-- the PATH): what a command changed is what `image list` shows next. Paths and names with a blank, a percent sign and a
-- leading minus arrive as they were typed. Whatever deletes asks, and no, <Esc> and the default leave everything.
-- A login goes by stdin: the password is in no argv, in no environment of a process, and in no message.
local NO = { "<CR>", "n", "<Esc>" }

---{ the command, the question, what must still be there (Lua), the program's argv after a yes, what is gone (Lua) }
local ASKS = {
  {
    "image remove tool:1",
    "Remove image tool:1?",
    [[_G.has_image("tool:1")]],
    [[{ "docker", "rmi", "tool:1" }]],
  },
  {
    "image prune",
    "Prune all dangling images?",
    [[_G.has_image("<none>:<none>")]],
    [[{ "docker", "image", "prune", "-f" }]],
  },
  {
    "volume remove data",
    "Remove volume data?",
    [[vim.uv.fs_stat(_G.state .. "/docker/volume/data") ~= nil]],
    [[{ "docker", "volume", "rm", "data" }]],
  },
  {
    "network remove front",
    "Remove network front?",
    [[vim.uv.fs_stat(_G.state .. "/docker/network/front") ~= nil]],
    [[{ "docker", "network", "rm", "front" }]],
  },
}

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
      ---Whether the engine has the image `ref`.
      function _G.has_image(ref)
        for name in vim.fs.dir(_G.state .. "/docker/i") do
          local f = vim.split(vim.fn.readfile(_G.state .. "/docker/i/" .. name)[1], "|", { plain = true })
          if f[2] .. ":" .. f[3] == ref then return true end
        end
        return false
      end
      _G.image("docker", "d00000000001", "<none>", "<none>")
      _G.set("docker", "secret", "s3cret %d -pw")
      _G.work = _G.tempdir() .. "/-my 100% work"
      _G.write(_G.work .. "/ctx/Dockerfile", { "FROM scratch" })
      vim.fn.chdir(_G.work)]],
    note = "a folder that starts with a minus and has a blank and a percent sign in its name",
  },
  { lua = "_G.clear()" },
  { keys = ":Sandbox image build tool:1 ./ctx<CR>" },
  { wait = [[_G.on_screen("Successfully tagged tool:1")]], note = "the output is on the screen, in a terminal" },
  { expect = [[_G.did({ { "docker", "build", "-t", "tool:1", "./ctx" } }) and _G.acts()[1].cwd == _G.work]] },
  { lua = "_G.fresh()" },
  { keys = ":Sandbox image list<CR>" },
  { wait = [[_G.on_screen("[tool:1]") and _G.on_screen("9.1MB")]], note = "the built image is in the list" },
  { keys = [[:Sandbox image save tool:1 "./my 50%20 -a.tar"<CR>]] },
  { wait = [[vim.uv.fs_stat(_G.work .. "/my 50%20 -a.tar") ~= nil]], note = "the file has the name that was typed" },
  { expect = [[_G.did({ { "docker", "save", "-o", "./my 50%20 -a.tar", "tool:1" } })]] },
  { lua = "_G.tick = vim.b.changedtick" },
  { keys = "R" },
  { wait = "vim.b.changedtick > _G.tick", note = "the answer is rendered" },
  { wait = [[_G.on_screen("[tool:1]")]] },
  { lua = [[_G.go("tool:1"); _G.clear()]] },
  { keys = "D" },
  { wait = [[_G.asked() and _G.on_screen("Remove image tool:1?")]] },
  { keys = "y" },
  { wait = [[not _G.has_image("tool:1")]] },
  { lua = "_G.tick = vim.b.changedtick" },
  { keys = "R" },
  { wait = "vim.b.changedtick > _G.tick", note = "the answer is rendered" },
  { wait = [[not _G.on_screen("[tool:1]")]], note = "removed: gone from the list" },
  { keys = [[:Sandbox image load "./my 50%20 -a.tar"<CR>]] },
  { wait = [[_G.has_image("tool:1")]] },
  { lua = "_G.tick = vim.b.changedtick" },
  { keys = "R" },
  { wait = "vim.b.changedtick > _G.tick", note = "the answer is rendered" },
  { wait = [[_G.on_screen("[tool:1]")]], note = "loaded: back in the list" },

  { keys = ":Sandbox volume create data<CR>" },
  { keys = ":Sandbox network create front<CR>" },
  { wait = ASKS[3][3] .. " and " .. ASKS[4][3] },
}

for i = 1, #ASKS do
  local cmd, question, there, argv = ASKS[i][1], ASKS[i][2], ASKS[i][3], ASKS[i][4]
  for n = 1, #NO + 1 do
    steps[#steps + 1] = { lua = "_G.fresh()" }
    steps[#steps + 1] = { keys = ":Sandbox " .. cmd .. "<CR>" }
    steps[#steps + 1] = { wait = ("_G.asked() and _G.on_screen(%q)"):format(question) }
    steps[#steps + 1] = { keys = NO[n] or "y", note = cmd .. ": " .. (NO[n] or "y") }
    if NO[n] then
      steps[#steps + 1] = { wait = "not _G.asked()" }
      steps[#steps + 1] = { lua = "vim.wait(150)" }
      steps[#steps + 1] = { expect = "_G.did({}) and " .. there, note = "nothing removed" }
    else
      steps[#steps + 1] = { wait = "not (" .. there .. ")" }
      steps[#steps + 1] = { expect = "_G.did({ " .. argv .. " })" }
    end
  end
end

local login = {
  { lua = [[_G.fresh(); _G.image("docker", "a00000000001", "reg.example.test/me/app", "2")]] },
  { keys = ":Sandbox image push reg.example.test/me/app:2<CR>" },
  { wait = [[_G.noted("Failed to push image reg.example.test/me/app:2")]], note = "not logged in: refused" },
  { input = ":Sandbox registry login reg.example.test<CR>" },
  { wait = [[_G.asked() and _G.on_screen("username")]] },
  { input = "me<CR>" },
  { wait = [[_G.asked() and _G.on_screen("password")]] },
  { input = "<Esc>", note = "<Esc> at the password: no login" },
  { wait = [[_G.noted("Login cancelled")]] },
  { lua = [[vim.cmd("stopinsert"); vim.cmd("silent! fclose!")]] },
  { expect = [[_G.did({ { "docker", "push", "reg.example.test/me/app:2" } })]] },
  { lua = "_G.fresh()" },
  { input = ":Sandbox registry login reg.example.test<CR>" },
  { wait = [[_G.asked() and _G.on_screen("username")]] },
  { input = "me<CR>" },
  { wait = [[_G.asked() and _G.on_screen("password")]] },
  { input = "s3cret %d -pw" },
  { wait = [[_G.on_screen("*************")]] },
  { expect = [[not _G.on_screen("s3cret")]], note = "masked while it is typed" },
  { input = "<CR>" },
  { wait = [[_G.noted("Logged in to reg.example.test")]], note = "the engine got the right password" },
  { expect = [[_G.did({ { "docker", "login", "--username", "me", "--password-stdin", "reg.example.test" } })]] },
  {
    expect = [[not vim.inspect(_G.calls()):find("s3cret", 1, true)
      and not vim.fn.execute("messages"):find("s3cret", 1, true)
      and not vim.inspect(require("lib.nvim.notify.popup").history("sandbox")):find("s3cret", 1, true)]],
    note = "the password is in no argv, in no environment and in no message",
  },
  { lua = [[vim.cmd("stopinsert")]] },
  { keys = ":Sandbox image push reg.example.test/me/app:2<CR>" },
  { wait = [[_G.noted("Image pushed successfully: reg.example.test/me/app:2")]], note = "logged in: accepted" },
  { keys = ":Sandbox registry logout reg.example.test<CR>" },
  { wait = [[_G.noted("Logged out of reg.example.test")]] },
  { lua = [[_G.before = #require("lib.nvim.notify.popup").history("sandbox")]] },
  { keys = ":Sandbox image push reg.example.test/me/app:2<CR>" },
  {
    wait = [[(function()
      local h = require("lib.nvim.notify.popup").history("sandbox")
      return #h > _G.before and vim.inspect(h[1]):find("Failed to push", 1, true) ~= nil
        or vim.inspect(h[#h]):find("Failed to push", 1, true) ~= nil and #h > _G.before + 1
    end)()]],
    note = "logged out: refused again",
  },
}
for i = 1, #login do
  steps[#steps + 1] = login[i]
end

return {
  id = "sandbox.engine-resources",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: image, volume, network and registry commands change the engine, removals after a yes",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = steps,
}
