-- compose against an engine that remembers (TESTS/sheets/_engine.lua, a stand-in on the PATH): up makes the containers
-- of the file, its progress stands in the statusline while it runs, down removes them (not only stops them) and only
-- after a yes to a question that names project, file and services. The project's folder has a leading minus, blanks and
-- a percent sign. The statusline component counts what the engine has, and shows no counts when it does not answer.
local NO = { "<CR>", "n", "<Esc>" }

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
      _G.work = _G.tempdir() .. "/-Shop 100% x"
      _G.file = _G.work .. "/compose.yml"
      _G.write(_G.file, { "services:", "  web:", "    image: alpine", "  db:", "    image: alpine" })
      _G.container("docker", "other", "running")
      _G.container("docker", "old", "exited")
      vim.fn.chdir(_G.work)
      local o = require("sandbox.config").options
      o.progress_style, o.status_cache_ttl_ms = "statusline", 100
      -- the user's statusline: the component, then the progress of what runs
      function _G.bar()
        return "<" .. require("sandbox.statusline").status() .. "> "
          .. table.concat(require("lib.nvim.progress.styles.statusline").active(), " ")
      end
      vim.o.laststatus = 3
      vim.o.statusline = "%{v:lua.bar()}"
      ---Whether the statusline as drawn holds `part`.
      function _G.bar_shows(part)
        vim.cmd("redrawstatus")
        local cells = {}
        for col = 1, vim.o.columns do cells[col] = vim.fn.screenstring(vim.o.lines - vim.o.cmdheight, col) end
        return table.concat(cells):find(part, 1, true) ~= nil
      end]],
    note = "a project with two services; one running and one stopped container of others",
  },
  { wait = [[_G.bar_shows("<docker (1/2)>")]], note = "running/total, as the engine has them" },
  { lua = [[_G.set("docker", "slow", "2"); _G.clear()]], note = "compose needs two seconds" },
  { keys = ":Sandbox compose up<CR>" },
  { wait = [[_G.bar_shows("docker compose")]], timeout = 1500, note = "the progress of up is in the statusline" },
  { expect = [[_G.is("docker", "shop100x-web-1") == ""]], note = "and up is still running" },
  { wait = [[_G.noted("Compose project started")]] },
  { wait = [[not _G.bar_shows("docker compose")]], note = "done: the progress is gone" },
  { expect = [[_G.did({ { "docker", "compose", "-f", _G.file, "up", "-d" } })]], note = "the path as it is" },
  { wait = [[_G.bar_shows("<docker (3/4)>")]], note = "both containers are counted" },
  { lua = [[_G.set("docker", "slow", nil)]] },
}

local function add(step)
  steps[#steps + 1] = step
end

for i = 1, #NO do
  add({ lua = "_G.clear()" })
  add({ keys = ":Sandbox compose down<CR>" })
  add({ wait = [[_G.asked() and _G.on_screen("Take down compose project 'shop100x'?")]] })
  add({ expect = [[_G.on_screen("the containers of db, web")]], note = "names what goes" })
  add({ keys = NO[i] })
  add({ wait = "not _G.asked()" })
  add({ lua = "vim.wait(150)" })
  add({ expect = [[_G.did({}) and _G.is("docker", "shop100x-web-1") == "running"]], note = "nothing taken down" })
end
add({ keys = ":Sandbox compose down<CR>" })
add({ wait = "_G.asked()" })
add({ keys = "y" })
add({ wait = [[_G.noted("Compose project stopped")]] })
add({ expect = [[_G.did({ { "docker", "compose", "-f", _G.file, "down" } })]] })
add({
  expect = [[_G.is("docker", "shop100x-web-1") == "" and _G.is("docker", "shop100x-db-1") == ""]],
  note = "removed, not only stopped",
})
add({ expect = [[_G.is("docker", "other") == "running" and _G.is("docker", "old") == "exited"]] })
add({ wait = [[_G.bar_shows("<docker (1/2)>")]] })
add({ lua = [[_G.set("docker", "stopped", "1")]], note = "the daemon stops" })
add({ wait = [[_G.bar_shows("<docker>")]], note = "no counts, no error" })
add({ expect = [[vim.v.errmsg == "" and not _G.noted("Cannot connect")]] })

return {
  id = "sandbox.engine-compose",
  -- no `feature`: under CI a feature sheet must not skip, and Windows cannot run this one
  title = "sandbox.nvim: compose up and down change the engine, with progress and counts in the drawn statusline",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 30, cols = 140 } },
  requires = { { lua = [[vim.fn.has("win32") == 0]], reason = "the engine with a memory is an sh script" } },
  limits = { wait = 10000 },
  steps = steps,
}
