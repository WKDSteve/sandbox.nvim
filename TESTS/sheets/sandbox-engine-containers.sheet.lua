-- The container list against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on the PATH): the rows,
-- the drawn colors and the state follow each command, and nothing that deletes runs before a yes. A question is
-- answered with its default, with n, with <Esc> and with y; a Visual selection asks once and takes only its rows.
local YES_NO = {
  { answer = "<CR>", note = "the default is No" },
  { answer = "n", note = "n: No" },
  { answer = "<Esc>", note = "<Esc>: No" },
}

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
      _G.container("docker", "web", "running")
      _G.container("docker", "db", "exited")
      _G.container("docker", "cache", "exited")
      _G.container("docker", "batch", "paused")]],
    note = "four containers",
  },
  { keys = ":Sandbox container list<CR>" },
  { wait = [[_G.on_screen("[running] web (")]] },
  { hl = { text = "[running]", group = "DiagnosticOk" }, note = "drawn as the colorscheme draws ok" },
  { hl = { text = "[exited]", group = "DiagnosticError" } },
  { hl = { text = "[paused]", group = "DiagnosticWarn" } },

  { lua = [[_G.go("web"); _G.clear()]] },
  { keys = "x", note = "stop the running one" },
  { wait = [[_G.is("docker", "web") == "exited"]] },
  { keys = "R" },
  { wait = [[_G.on_screen("[exited] web (")]], note = "the list shows the new state" },
  { expect = [[not _G.on_screen("[running]")]] },
  { lua = [[_G.go("db")]] },
  { keys = "s" },
  { wait = [[_G.is("docker", "db") == "running"]] },
  { keys = "R" },
  { wait = [[_G.on_screen("[running] db (")]] },
  { hl = { text = "[running]", group = "DiagnosticOk" }, note = "the color moved with the state" },
  {
    expect = [[_G.did({ { "docker", "stop", "--time=1", _G.id("web") }, { "docker", "start", _G.id("db") } })]],
    note = "exactly these two calls",
  },

  { lua = [[_G.go("db"); _G.clear()]] },
  { keys = "D", note = "remove a running container: the engine refuses" },
  { wait = [[_G.asked() and _G.on_screen("Remove container db (" .. _G.id("db") .. ")?")]] },
  { keys = "y" },
  { wait = [[_G.noted("Is it stopped?")]] },
  { expect = [[_G.is("docker", "db") == "running"]] },
}

local function add(step)
  steps[#steps + 1] = step
end

for i = 1, #YES_NO do
  add({ lua = [[_G.go("cache"); _G.clear()]] })
  add({ keys = "D" })
  add({ wait = [[_G.asked() and _G.on_screen("Remove container cache (" .. _G.id("cache") .. ")?")]] })
  add({ keys = YES_NO[i].answer, note = YES_NO[i].note })
  add({ wait = [[not _G.asked()]] })
  add({ lua = "vim.wait(200)" })
  add({ expect = [[_G.did({}) and _G.is("docker", "cache") == "exited"]], note = "nothing removed" })
end
add({ keys = "D" })
add({ wait = "_G.asked()" })
add({ keys = "y" })
add({ wait = [[_G.is("docker", "cache") == ""]], note = "yes: gone from the engine" })
add({ keys = "R" })
add({ wait = [[not _G.on_screen("cache")]], note = "and from the list" })
add({ expect = [[_G.did({ { "docker", "rm", _G.id("cache") } })]] })

-- a Visual selection
add({
  lua = [[for _, n in ipairs({ "m1", "m2", "m3", "m4" }) do _G.container("docker", n, "exited") end]],
  note = "four stopped containers more",
})
add({ keys = "R" })
add({ wait = [[_G.on_screen("m4")]] })
for i = 1, #YES_NO do
  add({ lua = [[_G.go("m2"); _G.clear()]] })
  add({ keys = "VjD" })
  add({ wait = [[_G.asked() and _G.on_screen("Remove 2 containers?")]] })
  add({ expect = [[_G.on_screen("m2 (") and _G.on_screen("m3 (")]], note = "names what it is about to remove" })
  add({ keys = YES_NO[i].answer, note = YES_NO[i].note })
  add({ wait = [[not _G.asked()]] })
  add({ lua = "vim.wait(200)" })
  add({ expect = [[_G.did({})]], note = "nothing removed" })
end
add({ lua = [[_G.go("m3"); _G.clear()]] })
add({ keys = "VkD", note = "selected upwards" })
add({ wait = "_G.asked()" })
add({ keys = "y" })
add({ wait = [[_G.is("docker", "m2") == "" and _G.is("docker", "m3") == ""]] })
add({ lua = "vim.wait(200)" })
add({
  expect = [[_G.is("docker", "m1") == "exited" and _G.is("docker", "m4") == "exited"]],
  note = "the neighbours of the selection stay",
})
add({ expect = [[_G.did({ { "docker", "rm", _G.id("m2") }, { "docker", "rm", _G.id("m3") } }, true)]] })
add({ expect = [[require("sandbox.config").options.confirm_destructive == true]], note = "the next one asks again" })

local tail = {
  { lua = "_G.clear()" },
  { keys = ":Sandbox container prune<CR>" },
  { wait = [[_G.asked() and _G.on_screen("Prune all stopped containers?")]] },
  { keys = "<Esc>" },
  { lua = "vim.wait(200)" },
  { expect = [[_G.did({}) and _G.is("docker", "m1") == "exited"]] },
  { keys = ":Sandbox container prune<CR>" },
  { wait = "_G.asked()" },
  { keys = "y" },
  { wait = [[_G.is("docker", "m1") == "" and _G.is("docker", "web") == ""]] },
  { expect = [[_G.is("docker", "db") == "running" and _G.is("docker", "batch") == "paused"]] },
  { expect = [[_G.did({ { "docker", "container", "prune", "-f" } })]] },

  -- the mouse: the menu acts on the row that was clicked, not on the one the cursor was on
  { lua = "_G.fresh()" },
  { keys = ":Sandbox container list<CR>" },
  { wait = [[_G.on_screen("[paused] batch (")]] },
  { lua = [[vim.cmd("only"); _G.go("db")]] },
  { input = "<RightMouse><3,1>", note = "right click on the second row" },
  { wait = [[_G.on_screen("Inspect") and _G.on_screen("Remove") and _G.on_screen("Unpause")]] },
  { input = "<Esc>" },
  { wait = [[not _G.on_screen("Unpause")]] },
  { expect = [[_G.did({})]], note = "closed: nothing done" },
  { input = "<RightMouse><3,1>" },
  { wait = [[_G.on_screen("Unpause")]] },
  { input = "jjjjjj", note = "down to Unpause" },
  { wait = [[vim.api.nvim_get_current_line():find("Unpause", 1, true) ~= nil]] },
  { input = "<CR>" },
  { wait = [[_G.is("docker", "batch") == "running"]] },
  { expect = [[_G.did({ { "docker", "unpause", _G.id("batch") } })]] },

  -- a reload that is answered while the question is open: the question stays, and a yes takes the container it named
  { lua = "_G.fresh()" },
  {
    lua = [[for _, n in ipairs({ "k1", "k2", "k3" }) do _G.container("docker", n, "exited") end]],
    note = "three stopped containers",
  },
  { keys = ":Sandbox container list<CR>" },
  { wait = [[_G.on_screen("k3 (")]] },
  {
    lua = [[_G.go("k2"); _G.set("docker", "slow", "1"); _G.container("docker", "a1", "exited")]],
    note = "a slow engine; one container more, above the others",
  },
  { keys = "RD", note = "reload, and remove k2 at once" },
  { wait = [[_G.asked() and _G.on_screen("Remove container k2 (" .. _G.id("k2") .. ")?")]] },
  { wait = [[_G.on_screen("a1 (")]], note = "the answer is on screen" },
  { lua = "vim.wait(200)" },
  { expect = [[_G.asked() and _G.on_screen("Remove container k2 (")]], note = "the question is still there" },
  { lua = [[_G.set("docker", "slow", nil)]] },
  { keys = "y" },
  { wait = [[_G.is("docker", "k2") == ""]] },
  { expect = [[_G.did({ { "docker", "rm", _G.id("k2") } })]] },
}
for i = 1, #tail do
  add(tail[i])
end

return {
  id = "sandbox.engine-containers",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: the container list follows the engine; remove, batch and prune take only what a yes names",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = steps,
}
