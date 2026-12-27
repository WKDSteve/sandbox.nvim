-- Which files `:Sandbox compose` names with `-f` has to be what `docker compose` would take by itself: `down` on
-- another file takes down another project. The cases were read from compose-go (`WithConfigFileEnv`,
-- `WithDefaultConfigPath`) and tried against `docker compose config`, which starts nothing.
---@diagnostic disable: need-check-nil

local compose_file = require("sandbox.util.compose_file")
local compose_override = require("sandbox.util.compose_override")

local SEP = vim.fn.has("win32") == 1 and ";" or ":"

--- Run `fn(dir)` with the cwd at `dir/<cwd>` of a fresh scratch directory holding `files` (path -> lines).
---@param files table<string, string[]>
---@param cwd string
---@param fn fun(dir: string)
local function project(files, cwd, fn)
  local dir = vim.fs.normalize(vim.fn.tempname())
  local here = cwd == "." and dir or (dir .. "/" .. cwd)
  vim.fn.mkdir(here, "p")
  for name, lines in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(dir .. "/" .. name), "p")
    vim.fn.writefile(lines, dir .. "/" .. name)
  end
  local previous = vim.fn.getcwd()
  vim.cmd("cd " .. vim.fn.fnameescape(here))
  -- as the editor spells it (short names, links)
  local root = vim.fs.normalize(vim.fn.getcwd())
  root = cwd == "." and root or vim.fs.dirname(root)
  local ok, err = pcall(fn, root)
  vim.cmd("cd " .. vim.fn.fnameescape(previous))
  vim.fn.delete(dir, "rf")
  assert(ok, err)
end

--- What would be named after `-f`, relative to `dir`.
---@param dir string
---@return string[]
local function chosen(dir)
  local file = assert(compose_file.find())
  local files = compose_override.with(file)
  local out = {}
  for _, path in ipairs(type(files) == "table" and files or { files }) do
    local relative = path:gsub("\\", "/"):gsub("^" .. vim.pesc(dir) .. "/", "")
    out[#out + 1] = relative
  end
  return out
end

local Y = { "services:", "  app:", "    image: alpine" }

describe("the compose files docker compose would take", function()
  local saved

  before_each(function()
    saved = { vim.env.COMPOSE_FILE, vim.env.COMPOSE_PATH_SEPARATOR }
    vim.env.COMPOSE_FILE, vim.env.COMPOSE_PATH_SEPARATOR = nil, nil
  end)

  after_each(function()
    vim.env.COMPOSE_FILE, vim.env.COMPOSE_PATH_SEPARATOR = saved[1], saved[2]
  end)

  it("are those of COMPOSE_FILE, all of them, relative to the cwd, and no override beside them", function()
    project({ ["a.yml"] = Y, ["b.yml"] = Y, ["compose.yaml"] = Y, ["compose.override.yml"] = Y }, ".", function(dir)
      vim.env.COMPOSE_FILE = "a.yml" .. SEP .. "b.yml"
      assert.are.same({ "a.yml", "b.yml" }, chosen(dir))
    end)
  end)

  it("take COMPOSE_PATH_SEPARATOR", function()
    project({ ["a.yml"] = Y, ["b.yml"] = Y }, ".", function(dir)
      vim.env.COMPOSE_FILE, vim.env.COMPOSE_PATH_SEPARATOR = "a.yml|b.yml", "|"
      assert.are.same({ "a.yml", "b.yml" }, chosen(dir))
    end)
  end)

  it("are those of the last COMPOSE_FILE line of the .env of the cwd", function()
    local env = { "COMPOSE_FILE=a.yml", "export COMPOSE_FILE='b.yml'  # the one" }
    project({ ["a.yml"] = Y, ["b.yml"] = Y, ["compose.yaml"] = Y, [".env"] = env }, ".", function(dir)
      assert.are.same({ "b.yml" }, chosen(dir))
    end)
  end)

  it("do not come from the .env of a parent directory", function()
    project({ ["a.yml"] = Y, ["compose.yaml"] = Y, [".env"] = { "COMPOSE_FILE=a.yml" } }, "sub", function(dir)
      assert.are.same({ "compose.yaml" }, chosen(dir))
    end)
  end)

  it("let the environment win over the .env", function()
    project({ ["a.yml"] = Y, ["b.yml"] = Y, [".env"] = { "COMPOSE_FILE=a.yml" } }, ".", function(dir)
      vim.env.COMPOSE_FILE = "b.yml"
      assert.are.same({ "b.yml" }, chosen(dir))
    end)
  end)

  it("are none, with the reason, when a listed file is missing: never the default in its place", function()
    project({ ["compose.yaml"] = Y }, ".", function()
      vim.env.COMPOSE_FILE = "gone.yml"
      local file, err = compose_file.find()
      assert.is_nil(file)
      assert.is_truthy(err:find("gone.yml", 1, true), err)
    end)
  end)

  it("are none, with the reason, when the .env line needs a variable filled in", function()
    project({ ["compose.yaml"] = Y, [".env"] = { "COMPOSE_FILE=${STAGE}.yml" } }, ".", function()
      local file, err = compose_file.find()
      assert.is_nil(file)
      assert.is_truthy(err:find("COMPOSE_FILE", 1, true), err)
    end)
  end)

  it("are the file of a parent before a podman-compose name nearer by, which docker compose does not know", function()
    project({ ["compose.yaml"] = Y, ["sub/podman-compose.yml"] = Y }, "sub", function(dir)
      assert.are.same({ "compose.yaml" }, chosen(dir))
    end)
  end)

  it("are for `down` the ones the question named, whatever changed while it was open", function()
    project({ ["a.yml"] = Y, ["b.yml"] = Y }, ".", function(dir)
      local asked, taken
      local fakes = {
        ["sandbox"] = {
          get_compose_engine = function()
            return {}
          end,
        },
        ["sandbox.util.confirm"] = {
          destructive = function(question, go)
            asked = question
            vim.env.COMPOSE_FILE = "b.yml"
            go()
          end,
        },
        ["sandbox.core.usecases.compose.down"] = function(_, files)
          taken = files
        end,
      }
      local before = {}
      for name, fake in pairs(fakes) do
        before[name], package.loaded[name] = package.loaded[name], fake
      end
      package.loaded["sandbox.bindings.usrcmds.compose_commands"] = nil
      vim.env.COMPOSE_FILE = "a.yml"
      require("sandbox.bindings.usrcmds.compose_commands").down()
      for name in pairs(fakes) do
        package.loaded[name] = before[name]
      end
      package.loaded["sandbox.bindings.usrcmds.compose_commands"] = nil
      assert.is_truthy(asked:find("a.yml", 1, true), asked)
      assert.are.equal(dir .. "/a.yml", (taken:gsub("\\", "/")))
    end)
  end)

  it("name the project after the .env of the cwd before that of the project", function()
    local files = {
      ["compose.yaml"] = Y,
      [".env"] = { "COMPOSE_PROJECT_NAME=fromproject" },
      ["sub/.env"] = { "COMPOSE_PROJECT_NAME=fromcwd" },
    }
    project(files, "sub", function()
      assert.are.equal("fromcwd", compose_file.project_name(assert(compose_file.find())))
    end)
  end)
end)
