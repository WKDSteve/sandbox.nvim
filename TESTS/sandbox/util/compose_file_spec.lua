local compose_file = require("sandbox.util.compose_file")

--- Run `fn(dir)` in a scratch dir, cleaning it up afterward either way.
---@param fn fun(dir: string): any, any
---@return any, any
local function with_tmpdir(fn)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local ok, a, b = pcall(fn, dir)
  vim.fn.delete(dir, "rf")
  if not ok then
    error(a, 0)
  end
  return a, b
end

--- Write `text` to a compose.yaml in a scratch dir and read its services.
---@param text string
---@return string[]|nil services, string|nil err
local function services_for(text)
  return with_tmpdir(function(dir)
    local path = dir .. "/compose.yaml"
    vim.fn.writefile(vim.split(text, "\n", { plain = true }), path)
    return compose_file.services(path)
  end)
end

describe("compose_file.services", function()
  it("lists the declared services, sorted", function()
    local services, err = services_for(table.concat({
      "services:",
      "  web:",
      "    image: nginx",
      "  db:",
      "    image: postgres",
    }, "\n"))

    assert.is_nil(err)
    assert.are.same({ "db", "web" }, services)
  end)

  it("does not need a running engine or a valid compose CLI -- it just reads the file", function()
    -- No engine/CLI is faked or stubbed here at all: a pure YAML read.
    local services, err = services_for(table.concat({
      "services:",
      "  only:",
      "    image: alpine",
    }, "\n"))

    assert.is_nil(err)
    assert.are.same({ "only" }, services)
  end)

  it("errors clearly when 'services:' is a list rather than a map", function()
    -- Not valid compose syntax, but valid YAML -- `pairs()` over a list
    -- yields integer indices, which must not be handed back as if they
    -- were service names ("1", "2", ...).
    local services, err = services_for(table.concat({
      "services:",
      "  - web",
      "  - db",
    }, "\n"))

    assert.is_nil(services)
    assert.is_not_nil(err)
    assert.is_not_nil(err and err:find("list", 1, true))
  end)

  it("errors clearly when there is no 'services:' key", function()
    local services, err = services_for("version: '3'\n")

    assert.is_nil(services)
    assert.is_not_nil(err)
    assert.is_not_nil(err and err:find("services", 1, true))
  end)

  -- lib.nvim's decoder used to drop a key without a value and now hands back its null marker, an empty table. Both
  -- answers are given here, so the case does not depend on the lib.nvim that is installed.
  describe("a key without a value", function()
    local NULL = require("lib.lua.null").NULL

    --- @param decoded table what the decoder answers
    --- @return string[]|nil services, string|nil err
    local function services_from(decoded)
      local real = package.loaded["lib.lua.yaml"]
      package.loaded["lib.lua.yaml"] = {
        simple_parse = function()
          return decoded
        end,
      }
      local ok, services, err = pcall(services_for, "services:")
      package.loaded["lib.lua.yaml"] = real
      assert(ok, services)
      return services, err
    end

    it("reads an empty 'services:' as none, not as a list", function()
      for _, decoded in ipairs({ {}, { services = NULL } }) do
        local services, err = services_from(decoded)
        assert.is_nil(services)
        assert.are.equal("no 'services:' key found", err)
      end
    end)

    it("still names a service that has no content", function()
      assert.are.same({ "db", "web" }, (services_from({ services = { web = NULL, db = { image = NULL } } })))
    end)
  end)

  it("errors clearly on malformed YAML rather than returning a wrong list", function()
    local services, err = services_for("services:\n  web:\n  bad indentation here")

    assert.is_nil(services)
    assert.is_not_nil(err)
  end)

  it("errors clearly when the file cannot be read", function()
    local services, err = compose_file.services("/no/such/compose.yaml")

    assert.is_nil(services)
    assert.is_not_nil(err)
    assert.is_not_nil(err and err:find("cannot be read", 1, true))
  end)
end)

describe("compose_file.project_name", function()
  local saved

  before_each(function()
    saved = vim.env.COMPOSE_PROJECT_NAME
    vim.env.COMPOSE_PROJECT_NAME = nil
  end)

  after_each(function()
    vim.env.COMPOSE_PROJECT_NAME = saved
  end)

  --- @param dir_name string
  --- @param compose string[]
  --- @param env? string[]
  --- @return string|nil
  local function name_for(dir_name, compose, env)
    return (
      with_tmpdir(function(dir)
        local project = dir .. "/" .. dir_name
        vim.fn.mkdir(project, "p")
        vim.fn.writefile(compose, project .. "/compose.yml")
        if env then
          vim.fn.writefile(env, project .. "/.env")
        end
        return compose_file.project_name(project .. "/compose.yml")
      end)
    )
  end

  it("is the directory, in the form compose gives it", function()
    assert.are.equal("myshop_v12", name_for("_My Shop_v1.2", { "services:", "  name: x" }))
    assert.are.equal("bcher", name_for("Bücher", { "services:" }))
  end)

  it("is the file's top-level name, whatever its quotes and comments", function()
    assert.are.equal("shop", name_for("dir", { "name: shop # the shop", "services:" }))
    assert.are.equal("shop", name_for("dir", { "services:", "  web:", "    image: a", 'name: "shop"' }))
  end)

  it("is COMPOSE_PROJECT_NAME before that, the environment before the .env", function()
    local compose, env = { "name: shop" }, { "A=1", "COMPOSE_PROJECT_NAME=from_env_file" }
    assert.are.equal("from_env_file", name_for("dir", compose, env))
    vim.env.COMPOSE_PROJECT_NAME = "from_env"
    assert.are.equal("from_env", name_for("dir", compose, env))
  end)

  it("takes a $NAME in the directory's name as it is, and the .env from that directory", function()
    vim.env.SANDBOX_SPEC_DIR = "other"
    local plain = name_for("$SANDBOX_SPEC_DIR-app", { "services:" })
    local from_env_file = name_for("$SANDBOX_SPEC_DIR-app", { "services:" }, { "COMPOSE_PROJECT_NAME=mine" })
    vim.env.SANDBOX_SPEC_DIR = nil

    assert.are.equal("sandbox_spec_dir-app", plain)
    assert.are.equal("mine", from_env_file)
  end)

  it("is unknown when it is made of variables, rather than wrong", function()
    assert.is_nil(name_for("dir", { "name: ${STAGE}-shop" }))
  end)
end)
