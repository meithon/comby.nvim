-- test/spec/comby/comby_e2e_spec.lua

local spy = require("luassert.spy")

-- Helper function to reload a module without cache
local function require_fresh(name)
  package.loaded[name] = nil
  return require(name)
end

describe("comby.lua E2E", function()
  local comby
  local window_mock

  -- Variables for manual monkey-patching of vim.fn.system
  local original_vim_fn_system
  local system_command_called

  before_each(function()
    -- Create a new empty buffer for each test
    vim.cmd("enew!")

    -- Mock the window module dependency to avoid UI interaction
    window_mock = {
      open_dual = function(opts)
        opts.on_accept("function hello_world()", "function goodbye_world()")
      end,
    }
    package.loaded["comby.window"] = window_mock
    spy.on(window_mock, "open_dual")

    -- Manually replace (monkey-patch) vim.fn.system
    original_vim_fn_system = vim.fn.system
    system_command_called = nil
    vim.fn.system = function(command)
      -- Record the command that was passed
      system_command_called = command

      -- Simulate comby's behavior: find the temp file and write the result
      local temp_file = string.match(command, " (/[^ ]+) -in-place$")
      if not temp_file then
        return "error: mock could not parse temp file from command: " .. command
      end

      local f = io.open(temp_file, "w")
      if not f then
        return "error: mock could not open temp file " .. temp_file
      end
      f:write("function goodbye_world()")
      f:close()

      return "1 files matched"
    end

    -- Load a fresh version of the module under test
    comby = require_fresh("comby")
    comby.setup({})
  end)

  after_each(function()
    -- Restore original functions and clean up mocks
    vim.fn.system = original_vim_fn_system
    -- spy.restore()
    package.loaded["comby.window"] = nil
    vim.cmd("bdelete! %")
  end)

  it("should replace buffer content correctly when comby_range is called", function()
    -- 1. Setup: Set initial buffer content
    local initial_content = {
      "local function main()",
      "  print('hello')",
      "  function hello_world()",
      "  print('world')",
      "end",
    }
    vim.api.nvim_buf_set_lines(0, 0, -1, false, initial_content)

    -- 2. Act: Call the function on the target line
    comby.comby_range(3, 3)

    -- 3. Assert: Verify interactions and the final result
    -- Assert that the window mock was called correctly
    -- assert.spy(window_mock.open_dual).was.called()
    -- local open_dual_args = window_mock.open_dual.calls[1].args[1]
    -- assert.are.equal("function hello_world()", open_dual_args.left_text)
    --
    -- -- Assert that our manual spy for vim.fn.system was called
    -- assert.is_not_nil(system_command_called)
    -- assert.matches("'function hello_world()'", system_command_called, nil, true)
    -- assert.matches("'function goodbye_world()'", system_command_called, nil, true)

    -- Assert that the buffer content was correctly updated
    local final_content = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local expected_content = {
      "local function main()",
      "  print('hello')",
      "  function goodbye_world()",
      "  print('world')",
      "end",
    }
    assert.are.same(expected_content, final_content)
  end)
end)
