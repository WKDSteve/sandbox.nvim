describe("util.confirm", function()
  local fake_kit
  local orig_yesno

  before_each(function()
    fake_kit = {}
    orig_yesno = require("lib.nvim.ui.dialog").yesno
    require("lib.nvim.ui.dialog").yesno = function(question, label, cb, opts)
      fake_kit.last_opts = { question = question, label = label, on_answer = cb, kind = opts and opts.kind }
    end
    package.loaded["sandbox.util.confirm"] = nil
    package.loaded["sandbox.config"] = nil
  end)

  after_each(function()
    require("lib.nvim.ui.dialog").yesno = orig_yesno
  end)

  it("routes through dialog.yesno with the given question", function()
    local config = require("sandbox.config")
    config.options.confirm_destructive = true

    local M = require("sandbox.util.confirm")
    local ran = false
    M.destructive("Delete container foo?", function()
      ran = true
    end)

    assert.are.equal("Delete container foo?", fake_kit.last_opts.question)
    assert.are.equal("danger", fake_kit.last_opts.kind)
    assert.is_false(ran)

    fake_kit.last_opts.on_answer(true)
    assert.is_true(ran)
  end)

  it("does not run on_confirm when answer is No", function()
    local config = require("sandbox.config")
    config.options.confirm_destructive = true

    local M = require("sandbox.util.confirm")
    local ran = false
    M.destructive("Delete container foo?", function()
      ran = true
    end)

    fake_kit.last_opts.on_answer(false)
    assert.is_false(ran)
  end)

  it("does not ask when forced", function()
    require("sandbox.config").options.confirm_destructive = true

    local ran = false
    require("sandbox.util.confirm").destructive("Delete container foo?", function()
      ran = true
    end, { force = true, no_ui = "refused" })

    assert.is_true(ran)
    assert.is_nil(fake_kit.last_opts)
  end)

  it("refuses with no UI attached when told to, and asks once there is one", function()
    require("sandbox.config").options.confirm_destructive = true
    local real_uis, real_notify = vim.api.nvim_list_uis, package.loaded["sandbox.notify"]
    local uis, warned, ran = {}, {}, false
    vim.api.nvim_list_uis = function()
      return uis
    end
    package.loaded["sandbox.notify"] = {
      warn = function(msg)
        warned[#warned + 1] = msg
      end,
    }
    local ok, err = pcall(function()
      local confirm = require("sandbox.util.confirm")
      local function ask()
        confirm.destructive("Take it down?", function()
          ran = true
        end, { no_ui = "nobody to ask" })
      end
      ask()
      assert.are.same({ "nobody to ask" }, warned)
      assert.is_nil(fake_kit.last_opts)

      uis = { { chan = 1 } }
      ask()
      assert.are.equal("Take it down?", fake_kit.last_opts.question)
      assert.are.equal(1, #warned)
      assert.is_false(ran)
    end)
    vim.api.nvim_list_uis, package.loaded["sandbox.notify"] = real_uis, real_notify
    assert(ok, err)
  end)

  it("skips the prompt entirely when confirm_destructive is false", function()
    local config = require("sandbox.config")
    config.options.confirm_destructive = false

    local M = require("sandbox.util.confirm")
    local ran = false
    M.destructive("Delete container foo?", function()
      ran = true
    end)

    assert.is_true(ran)
    assert.is_nil(fake_kit.last_opts)
  end)
end)
