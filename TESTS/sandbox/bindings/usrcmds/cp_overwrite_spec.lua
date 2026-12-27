-- `:Sandbox container cp <container>:<path> <host path>` asks before `docker cp` writes over a file on this
-- machine. The usecase is a fake that writes the destination the way docker does, so no program is started; the
-- dialog and the list of UIs are replaced.

describe("bindings.usrcmds.container_commands.cp over a file that is there", function()
  local faked = {
    "sandbox",
    "sandbox.notify",
    "lib.nvim.ui.dialog",
    "sandbox.core.usecases.containers.cp_container",
    "sandbox.util.confirm",
    "sandbox.bindings.usrcmds.container_commands",
  }
  local saved, uis, attached, asked, answer, copies, dir, cp

  local function write(path, text)
    vim.fn.writefile({ text }, path)
  end

  local function read(path)
    return table.concat(vim.fn.readfile(path), "\n")
  end

  before_each(function()
    saved = {}
    for _, name in ipairs(faked) do
      saved[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    asked, answer, copies, attached = {}, false, 0, { {} }
    dir = vim.fs.normalize(vim.fn.tempname() .. "-sandbox-ask")
    vim.fn.mkdir(dir .. "/into", "p")
    write(dir .. "/notes.txt", "keep me")
    write(dir .. "/into/app.db", "keep me")

    local function silent() end
    package.loaded["sandbox.notify"] = { info = silent, warn = silent, error = silent }
    package.loaded["sandbox"] = {
      get_engine = function()
        return "docker"
      end,
    }
    package.loaded["lib.nvim.ui.dialog"] = {
      yesno = function(question, _, cb)
        asked[#asked + 1] = question
        cb(answer)
      end,
    }
    package.loaded["sandbox.core.usecases.containers.cp_container"] = function(_, src, dest, cb)
      copies = copies + 1
      if vim.fn.isdirectory(dest) == 1 then
        dest = (dest:gsub("[/\\]+$", "")) .. "/" .. src:match("[^/:]*$")
      end
      if not dest:find("box:", 1, true) then
        write(dest, "from the container")
      end
      cb(true)
    end
    uis = vim.api.nvim_list_uis
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.api.nvim_list_uis = function()
      return attached
    end
    cp = require("sandbox.bindings.usrcmds.container_commands").cp
  end)

  after_each(function()
    vim.api.nvim_list_uis = uis
    for _, name in ipairs(faked) do
      package.loaded[name] = saved[name]
    end
    vim.fn.delete(dir, "rf")
  end)

  it("no: the file is as it was and nothing is copied", function()
    cp("box:/data/x", dir .. "/notes.txt")
    assert.are.equal(1, #asked)
    assert.are.equal(0, copies)
    assert.are.equal("keep me", read(dir .. "/notes.txt"))
  end)

  it("no: the file of that name in a destination folder stays", function()
    cp("box:/data/app.db", dir .. "/into")
    assert.are.equal(1, #asked)
    assert.are.equal("keep me", read(dir .. "/into/app.db"))
  end)

  it("no: a folder's content is not poured over a folder that holds files", function()
    cp("box:/data/.", dir .. "/into")
    assert.are.equal(1, #asked)
    assert.are.equal(0, copies)
  end)

  it("yes: copied", function()
    answer = true
    cp("box:/data/x", dir .. "/notes.txt")
    assert.are.equal("from the container", read(dir .. "/notes.txt"))
  end)

  it("force: copied without a question", function()
    cp("box:/data/x", dir .. "/notes.txt", { force = true })
    assert.are.equal(0, #asked)
    assert.are.equal("from the container", read(dir .. "/notes.txt"))
  end)

  it("no UI: nothing is written", function()
    attached = {}
    cp("box:/data/x", dir .. "/notes.txt")
    assert.are.equal(0, #asked)
    assert.are.equal("keep me", read(dir .. "/notes.txt"))
  end)

  it("a new file and a copy into the container are not asked about", function()
    cp("box:/data/x", dir .. "/new.txt")
    cp("box:/data/other", dir .. "/into")
    cp(dir .. "/notes.txt", "box:/tmp/notes.txt")
    assert.are.equal(0, #asked)
    assert.are.equal(3, copies)
  end)
end)
