-- Live check with the REAL telescope.nvim, section 11 of ALL/manual-test-checklists/sandbox.md: `:Telescope
-- sandbox containers` and `images` list what the engine has, a few letters leave the one meant, and each key
-- acts on exactly that one. The engine is the stand-in with a memory (TESTS/sheets/_engine.lua). telescope.nvim
-- and plenary.nvim come from $<NAME>_DIR, .deps, siblings or what lazy.nvim installed; a reported skip without
-- them, so no feature.
local PLUGINS = [["plenary.nvim", "telescope.nvim"]]

local steps = {
  {
    lua = ([[local plugins = dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua")
      plugins.add(%s)
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_engine.lua")
      _G.container("docker", "web", "running")
      _G.container("docker", "mysql", "exited")
      _G.container("docker", "cache", "exited")
      _G.image("docker", "aaa111aaa111aaa1", "alpine", "edge")
      _G.image("docker", "bbb222bbb222bbb2", "nginx", "1.27")
      require("telescope").setup({})
      require("telescope").load_extension("sandbox")
      ---The entries the picker shows, sorted; "" while none is open.
      function _G.listed()
        if vim.bo.filetype ~= "TelescopePrompt" then return "" end
        local picker = require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
        if not picker or not picker.manager then return "" end -- not searched yet
        local out = {}
        for entry in picker.manager:iter() do out[#out + 1] = entry.value.name or entry.value.repository or "?" end
        table.sort(out)
        return table.concat(out, " ")
      end
      ---No picker is open any more.
      function _G.closed()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          if vim.bo[vim.api.nvim_win_get_buf(win)].filetype:find("^Telescope") then return false end
        end
        return true
      end]]):format(PLUGINS),
    note = "three containers and two images, telescope with the extension",
  },
}

local function add(step)
  steps[#steps + 1] = step
end

---Open the picker, see all containers, type until only `name` is left.
---@param all string
---@param name string
local function pick(all, name)
  add({ lua = "_G.clear()" })
  add({ keys = ":Telescope sandbox containers<CR>" })
  add({ wait = ([[_G.listed() == %q]]):format(all), note = "all of them" })
  add({ wait = [[vim.fn.mode() == "i"]], note = "its prompt takes letters" })
  add({ input = name }) -- `keys` would end insert mode
  add({ wait = ([[_G.listed() == %q]]):format(name), note = "only the one meant" })
end

local ALL = "cache mysql web"

pick(ALL, "web")
add({ expect = [[_G.on_screen("[running] web (" .. _G.id("web"):sub(1, 12) .. ")")]] })
add({ expect = [[not _G.on_screen("] mysql (")]] })
add({ input = "<C-x>", note = "stop" })
add({ wait = [[_G.is("docker", "web") == "exited" and _G.closed()]] })
add({ expect = [[_G.did({ { "docker", "stop", _G.id("web") } })]], note = "exactly this call" })

pick(ALL, "mysql")
add({ input = "<C-s>", note = "start" })
add({ wait = [[_G.is("docker", "mysql") == "running" and _G.closed()]] })
add({ expect = [[_G.did({ { "docker", "start", _G.id("mysql") } })]] })

pick(ALL, "mysql")
add({ expect = [[_G.on_screen("[running] mysql (")]], note = "the new state is in the list" })
add({ input = "<C-r>", note = "restart" })
add({ wait = [[#_G.acts() > 0 and _G.closed()]] })
add({ expect = [[_G.did({ { "docker", "restart", _G.id("mysql") } })]] })

pick(ALL, "cache")
add({ input = "<C-d>", note = "remove asks first" })
add({ wait = [[_G.asked() and _G.on_screen("Remove container cache (" .. _G.id("cache") .. ")?")]] })
add({ keys = "n" })
add({ wait = "not _G.asked()" })
add({ steady = 200 })
add({ expect = [[_G.did({}) and _G.is("docker", "cache") == "exited"]], note = "no: nothing removed" })
pick(ALL, "cache")
add({ input = "<C-d>" })
add({ wait = [[_G.asked() and _G.on_screen("Remove container cache (")]] })
add({ keys = "y" })
add({ wait = [[_G.is("docker", "cache") == ""]], note = "yes: gone" })
add({ expect = [[_G.did({ { "docker", "rm", _G.id("cache") } })]] })

pick("mysql web", "web")
add({ input = "<Esc><Esc>", note = "left without a choice" })
add({ wait = "_G.closed()" })
add({ steady = 200 })
add({ expect = "_G.did({})", note = "nothing was called" })

pick("mysql web", "web")
add({ input = "<CR>", note = "inspect" })
add({ wait = [[_G.closed() and #_G.acts() > 0]] })
add({ expect = [[_G.did({ { "docker", "inspect", _G.id("web") } })]] })
add({ wait = [[_G.text():find(_G.id("web"), 1, true) ~= nil]], note = "its data is open" })
add({ expect = [[vim.fn.mode() == "n"]] })
add({ lua = "_G.fresh()" })

add({ keys = ":Telescope sandbox images<CR>" })
add({ wait = [[_G.listed() == "alpine nginx"]], note = "the images" })
add({ wait = [[vim.fn.mode() == "i"]] })
add({ input = "nginx" })
add({ wait = [[_G.listed() == "nginx"]] })
add({ expect = [[_G.on_screen("nginx:1.27")]] })
add({ input = "<Esc><Esc>" })
add({ wait = "_G.closed()" })

return {
  id = "sandbox.telescope-live",
  title = "sandbox.nvim: the real telescope.nvim lists the containers and each key acts on the one chosen",
  task = "sandbox.nvim/manual-checklist-run",
  engine = "rpc",
  sizes = { { rows = 40, cols = 140 } },
  limits = { wait = 10000 }, -- the programs start slowly on a busy machine
  requires = {
    {
      lua = ([[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua").has(%s)]]):format(PLUGINS),
      reason = "telescope.nvim or plenary.nvim is not installed",
    },
    { lua = [[vim.fn.has("win32") == 0]], reason = "the stand-in engine is a shell script" },
  },
  steps = steps,
}
