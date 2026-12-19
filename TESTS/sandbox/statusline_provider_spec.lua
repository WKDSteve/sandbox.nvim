---@diagnostic disable: undefined-global
-- sandbox.statusline follows the statusline provider contract of lib.nvim (`Lib.Statusline.Provider`): `status` is a
-- string for no buffer, the current one and an invalid one, `lualine_component` a function. No engine is reached:
-- `sandbox` is a double that knows no engine, so `status()` has nothing to ask (and starts no process).

describe("sandbox.statusline provider contract", function()
  after_each(function()
    package.loaded["sandbox.statusline"] = nil
    package.loaded["sandbox"] = nil
  end)

  it("holds to lib.nvim.ui.statusline.provider.check", function()
    package.loaded["sandbox.statusline"] = nil
    package.loaded["sandbox"] = {
      resolve_engine_name = function() end,
      peek_engine_name = function() end,
      when_engine_known = function(on_done)
        on_done()
      end,
      get_engine = function() end,
    }
    local ok, problems = require("lib.nvim.ui.statusline.provider").check(require("sandbox.statusline"))
    assert.is_true(ok, table.concat(problems, "; "))
  end)
end)
