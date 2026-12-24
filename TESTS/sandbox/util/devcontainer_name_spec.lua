--- The container name of a devcontainer project, and which existing container is the project's.
local names = require("sandbox.util.devcontainer_name")

describe("devcontainer_name.of", function()
  it("is the same for one folder and another for a folder of the same name elsewhere", function()
    local a, b = names.of("/home/me/one/app", false), names.of("/home/me/two/app", false)
    assert.are.equal(a, names.of("/home/me/one/app", false))
    assert.are.equal(a, names.of("/home/me/one/app/", false))
    assert.are_not.equal(a, b)
    assert.are_not.equal(names.of("/w/my proj", false), names.of("/w/my_proj", false))
  end)

  it("is a name every engine takes", function()
    local long = "/w/" .. ("long"):rep(60)
    for _, dir in ipairs({ "/w/my proj 100%", "/w/-x", "/w/Ünï", "/", long, "C:\\Users\\a b\\P" }) do
      local name = names.of(dir, dir:find("^C") ~= nil)
      assert.is_truthy(name:find("^sandbox%-devcontainer%-[%w_.-]*%-%x%x%x%x%x%x%x%x%x%x$"), name)
      assert.is_true(#name <= 128, name)
    end
  end)

  it("follows a link to the folder", function()
    local root = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")) .. "/devcontainer-name"
    vim.fn.mkdir(root .. "/real", "p")
    local linked = vim.uv.fs_symlink(root .. "/real", root .. "/link", { dir = true, junction = true })
    if not linked then
      vim.fn.delete(root, "rf")
      print("n/a  this system lets the test make no link to a folder")
      return
    end
    local real, link = names.of(root .. "/real"), names.of(root .. "/link")
    local same = names.same_folder(root .. "/real", root .. "/link")
    vim.fn.delete(root, "rf")
    assert.are.equal(real, link)
    assert.is_true(same)
  end)
end)

describe("devcontainer_name.same_folder", function()
  it("reads the spellings of Windows, WSL and Docker Desktop as one folder", function()
    local want = "C:\\Users\\Me\\My Proj"
    for _, spelling in ipairs({
      "c:/users/me/my proj/",
      "/mnt/c/Users/Me/My Proj",
      "/run/desktop/mnt/host/c/Users/me/My Proj",
      "/host_mnt/c/users/me/my proj",
    }) do
      assert.is_true(names.same_folder(want, spelling, true), spelling)
      assert.are.equal(names.of(want, true), names.of(spelling, true), spelling)
    end
    assert.is_true(names.same_folder("C:\\", "/mnt/c", true))
    assert.is_false(names.same_folder(want, "D:\\Users\\Me\\My Proj", true))
    assert.is_false(names.same_folder(want, "C:\\Users\\Me\\My Proj 2", true))
  end)

  it("reads a share of the own WSL distro as its Linux path and keeps the case inside", function()
    local saved = vim.env.WSL_DISTRO_NAME
    vim.env.WSL_DISTRO_NAME = "Ubuntu"
    local own = names.same_folder("\\\\wsl.localhost\\ubuntu\\home\\me\\App", "/home/me/App", true)
    local case = names.same_folder("\\\\wsl$\\Ubuntu\\home\\me\\app", "/home/me/App", true)
    local other = names.same_folder("\\\\wsl$\\Debian\\home\\me\\App", "/home/me/App", true)
    vim.env.WSL_DISTRO_NAME = saved
    assert.is_true(own)
    assert.is_false(case)
    assert.is_false(other)
    assert.is_true(names.same_folder("\\\\wsl$\\Debian\\home\\x", "//wsl.localhost/debian/home/x", true))
  end)

  it("tells folders apart that differ in case or in a backslash, away from Windows", function()
    assert.is_false(names.same_folder("/mnt/c/A", "/mnt/c/a", false))
    assert.is_false(names.same_folder("/w/a\\b", "/w/a/b", false))
  end)
end)

describe("devcontainer_name.resolve", function()
  local DIR = "/home/me/my proj"
  local OLD = "sandbox-devcontainer-my_proj"
  local NONE = { "[sandbox.nvim] Error inspecting container:\nError: No such object: x" }

  --- @param answers table<string, any> by container name; any other name: no such object
  --- @return Sandbox.Devcontainer.Found
  local function resolve(answers)
    local found
    names.resolve(
      {
        inspect_container = function(name, on_done)
          on_done(answers[name] or NONE)
        end,
      },
      DIR,
      function(f)
        found = f
      end
    )
    return found
  end

  --- @param source string
  local function mounted(source)
    return { State = { Status = "exited" }, Mounts = { { Type = "bind", Source = source, Destination = "/w" } } }
  end

  it("keeps the container of the old name when its mount is this folder", function()
    assert.are.same({ name = OLD, exists = true, running = false }, resolve({ [OLD] = mounted(DIR) }))
    local asked_for = { State = { Status = "running" }, Mounts = {}, HostConfig = { Binds = { DIR .. ":/w:rw" } } }
    assert.are.same({ name = OLD, exists = true, running = true }, resolve({ [OLD] = asked_for }))
  end)

  it("leaves the container of another folder alone", function()
    assert.are.same({ name = names.of(DIR) }, resolve({ [OLD] = mounted("/home/me/other/my proj") }))
  end)

  it("names the container whose mount cannot be read", function()
    for label, answer in pairs({
      ["no mount"] = { State = { Status = "running" }, Mounts = {} },
      ["a volume"] = { State = {}, Mounts = { { Type = "volume", Source = "/var/lib/v", Destination = "/w" } } },
      ["a folder of the engine's own machine"] = mounted("/run/desktop/mnt/host/wsl/docker-desktop-bind-mounts/U/3f"),
      ["no JSON"] = { "[sandbox.nvim] Invalid JSON output:\nx" },
    }) do
      assert.are.same({ name = names.of(DIR), unreadable = OLD }, resolve({ [OLD] = answer }), label)
    end
  end)

  it("takes an image of that name for no container", function()
    assert.are.same({ name = names.of(DIR) }, resolve({ [OLD] = { Id = "sha256:1", RepoTags = { OLD .. ":latest" } } }))
  end)

  it("prefers the container of the new name", function()
    local found = resolve({ [names.of(DIR)] = mounted(DIR), [OLD] = mounted(DIR) })
    assert.are.same({ name = names.of(DIR), exists = true, running = false }, found)
  end)

  it("does not call a daemon that is down a container of somebody", function()
    local down = { "Error inspecting container:\ndial unix /var/run/docker.sock: connect: no such file or directory" }
    assert.are.same({ name = names.of(DIR) }, resolve({ [names.of(DIR)] = down, [OLD] = down }))
  end)
end)
