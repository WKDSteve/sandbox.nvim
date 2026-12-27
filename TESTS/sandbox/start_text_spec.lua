-- A start of a program that is not there names it, not the placeholder path lib.nvim starts it as.

describe("a failed start", function()
  it("names the program", function()
    local start_argv = require("sandbox.util.start_argv")
    local start_text = require("sandbox.util.start_text")
    local missing = "sandbox-no-such-program"

    local function names_the_program(raised, what)
      local text = tostring(raised)
      assert.is_true(text:find(missing, 1, true) ~= nil or text:find("ENOENT", 1, true) ~= nil, what .. ": " .. text)
      assert.is_true(text:find("not on PATH", 1, true) == nil, what .. " shows the placeholder path: " .. text)
    end

    -- nothing is started: the stand-ins raise what Neovim raises for a program that is not there
    local system, jobstart = vim.system, vim.fn.jobstart
    local function missing_program(argv)
      error("ENOENT: no such file or directory (cmd): '" .. argv[1] .. "'", 0)
    end
    rawset(vim, "system", missing_program)
    rawset(vim.fn, "jobstart", missing_program)

    local results = {}
    for _, name in ipairs({ "system", "jobstart" }) do
      results[name] = { pcall(start_text[name], start_argv({ missing })) }
    end
    -- a protected start, as the call sites do it
    local ran, why = pcall(vim.system, start_argv({ missing }))

    rawset(vim, "system", system)
    rawset(vim.fn, "jobstart", jobstart)

    for name, result in pairs(results) do
      assert.is_true(not result[1], name .. " raises")
      names_the_program(result[2], name)
    end
    assert.is_true(not ran, "a missing program does not start")
    names_the_program(start_text.text(why), "pcall")
  end)
end)
