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

  local original_vim_fn_system
  local system_command_called
  local system_content_passed
  local open_interactive_args

  before_each(function()
    vim.cmd("enew!")

    open_interactive_args = nil
    window_mock = {
      open_interactive = function(opts)
        open_interactive_args = opts
        opts.on_change("function hello_world()", "function goodbye_world()")
        opts.on_accept("function hello_world()", "function goodbye_world()")
      end,
      update_preview = function(text)
        -- mock this function
      end,
    }
    package.loaded["comby.window"] = window_mock
    spy.on(window_mock, "open_interactive")
    spy.on(window_mock, "update_preview")

    original_vim_fn_system = vim.fn.system
    system_command_called = nil
    system_content_passed = nil
    vim.fn.system = function(command, content)
      system_command_called = command
      system_content_passed = content

      local comby_json_result = [[{"rewritten_source": "function goodbye_world()"}]]
      return comby_json_result
    end

    comby = require_fresh("comby")
    comby.setup({})
  end)

  after_each(function()
    vim.fn.system = original_vim_fn_system
    package.loaded["comby.window"] = nil
    vim.cmd("bdelete! %")
  end)

  it("should replace buffer content correctly when comby_range is called", function()
    local initial_content = {
      "local function main()",
      "  print('hello')",
      "  function hello_world()",
      "  print('world')",
      "end",
    }
    vim.api.nvim_buf_set_lines(0, 0, -1, false, initial_content)

    comby.comby_range(3, 3)

    assert.spy(window_mock.open_interactive).was.called()
    assert.is_not_nil(open_interactive_args)
    assert.are.equal("function hello_world()", open_interactive_args.match_text)

    assert.spy(window_mock.update_preview).was.called_with("function goodbye_world()")

    assert.is_not_nil(system_command_called)
    assert.matches("'function hello_world()'", system_command_called, nil, true)
    assert.matches("'function goodbye_world()'", system_command_called, nil, true)
    assert.are.equal("function hello_world()", system_content_passed)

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