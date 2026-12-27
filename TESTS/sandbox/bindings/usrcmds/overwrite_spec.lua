-- `image save` and `wsl export` write over what is at the path without a word of their own. The commands ask first
-- ("No" is the default of the dialog) and, with nobody to ask, write nothing. The engines are faked.
---@diagnostic disable: need-check-nil

describe("saving over a file that is there", function()
  local calls, asked, warned, answer, uis
  local saved = {}
  local real_uis = vim.api.nvim_list_uis
  local there, gone

  local function set(name, value)
    saved[name] = package.loaded[name] or false
    package.loaded[name] = value
  end

  before_each(function()
    calls, asked, warned, answer, uis = {}, {}, {}, false, { {} }
    there = vim.fs.normalize(vim.fn.tempname()) .. ".tar"
    vim.fn.writefile({ "kept" }, there)
    gone = there .. ".new"
    vim.api.nvim_list_uis = function()
      return uis
    end
    set("sandbox", {
      get_engine = function()
        return {}
      end,
    })
    set("sandbox.notify", {
      info = function() end,
      error = function() end,
      warn = function(text)
        warned[#warned + 1] = text
      end,
    })
    set("lib.nvim.ui.dialog", {
      yesno = function(prompt, _, on_answer)
        asked[#asked + 1] = prompt
        on_answer(answer)
      end,
    })
    set("sandbox.core.usecases.images.save_image", function(_, _, path)
      calls[#calls + 1] = path
    end)
    set("sandbox.core.usecases.wsl.export_distro", function(_, _, path)
      calls[#calls + 1] = path
    end)
    set("sandbox.adapters.wsl.engine", {})
    set("sandbox.bindings.usrcmds.image_commands", nil)
    set("sandbox.bindings.usrcmds.wsl_commands", nil)
  end)

  after_each(function()
    vim.api.nvim_list_uis = real_uis
    for name, value in pairs(saved) do
      package.loaded[name] = value or nil
    end
    saved = {}
    vim.fn.delete(there)
  end)

  local COMMANDS = {
    ["image save"] = function(path, opts)
      require("sandbox.bindings.usrcmds.image_commands").save("alpine", path, opts)
    end,
    ["wsl export"] = function(path, opts)
      require("sandbox.bindings.usrcmds.wsl_commands").export("Ubuntu", path, opts)
    end,
  }

  for name, run in pairs(COMMANDS) do
    it(name .. " asks, and writes nothing on No", function()
      run(there)
      assert.are.equal(1, #asked)
      assert.is_truthy(asked[1]:find(there, 1, true), asked[1])
      assert.are.same({}, calls)
    end)

    it(name .. " writes on Yes, and does not ask where nothing is there", function()
      answer = true
      run(there)
      run(gone)
      assert.are.same({ there, gone }, calls)
      assert.are.equal(1, #asked)
    end)

    it(name .. " refuses without a UI, and overwrites with force", function()
      uis = {}
      run(there)
      assert.are.same({}, calls)
      assert.are.same({ 0, 1 }, { #asked, #warned })
      run(there, { force = true })
      assert.are.same({ there }, calls)
    end)
  end
end)
