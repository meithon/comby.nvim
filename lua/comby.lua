local my_cool_module = require("comby.my_cool_module")
local util = require("comby.util")

local virt_replace = require("comby.virt_replace")
local window = require("comby.window")

local M = {}

local default_options = {}

local function with_defaults(options)
	-- return {
	--    name = options.name or "John Doe"
	-- }
	return vim.tbl_deep_extend("force", default_options, options or {})
end

local function shell_escape(str)
	return "'" .. string.gsub(str, "'", "'\\''") .. "'"
end

---@class CombyResult
---@field uri string
---@field rewritten_source string
---@field in_place_substitutions InPlaceSubstitution[]
---@field diff string

---@class InPlaceSubstitution
---@field range Range
---@field replacement_content string
---@field environment EnvironmentVariable[]

---@class Range
---@field start Offset
---@field end Offset

---@class Offset
---@field offset number
---@field line number
---@field column number

---@class EnvironmentVariable
---@field variable string
---@field value string
---@field range Range

---@param match string
---@param rewrite string
---@return CombyResult
local function comby_preview(match, rewrite, content)
	local escaped_match = shell_escape(match)
	local escaped_rewrite = shell_escape(rewrite)
	local command = string.format("comby %s %s -stdin -json-lines", escaped_match, escaped_rewrite)
	local result = vim.fn.system(command, content)
	-- __AUTO_GENERATED_PRINT_VAR_START__
	print([==[comby_preview result:]==], vim.inspect(result)) -- __AUTO_GENERATED_PRINT_VAR_END__

	-- comby_preview result: "{\"uri\":null,\"rewritten_source\":\"\\twindow.open_dual({\\n\\t\\tleft_text = selected_text,\\n\\t\\tright_text = selected_text,\\n\\t\\tfiletype = filetype,\\n\\t\\ton_accept = on_accept,\\n\\t\\ton_change = on_change,\\n\\t})-\",\"in_place_substitutions\":[{\"range\":{\"start\":{\"offset\":0,\"line\":-1,\"column\":-1},\"end\":{\"offset\":156,\"line\":-1,\"column\":-1}},\"replacement_content\":\"\\twindow.open_dual({\\n\\t\\tleft_text = selected_text,\\n\\t\\tright_text = selected_text,\\n\\t\\tfiletype = filetype,\\n\\t\\ton_accept = on_accept,\\n\\t\\ton_change = on_change,\\n\\t})-\",\"environment\":[]}],\"diff\":\"--- /dev/null\\n+++ /dev/null\\n@@ -4,4 +4,4 @@\\n \\t\\tfiletype = filetype,\\n \\t\\ton_accept = on_accept,\\n \\t\\ton_change = on_change,\\n-\\t})\\n\\\\ No newline at end of file\\n+\\t})-\\n\\\\ No newline at end of file\"}\n\nWARNING: the GENERIC matcher was used, because a language could not be inferred from the file extension(s). The GENERIC matcher may miss matches. See '-list' to set a matcher for a specific language and to remove this warning, or add -matcher .generic to suppress this warning.\n"

	if result and result:match("no matches") then
		vim.notify("Comby: No matches found.", vim.log.levels.INFO)
		return nil -- Not an error, but no changes were made.
	end

	-- Filter out the warning message
	if result then
		local lines = vim.split(result, "\n")
		local filtered_lines = {}
		for _, line in ipairs(lines) do
			if not line:match("^WARNING:") then
				table.insert(filtered_lines, line)
			end
		end
		result = table.concat(filtered_lines, "\n")
	end

	return vim.json.decode(result)
end

function M.setup(options)
	M.options = with_defaults(options)

	vim.api.nvim_create_user_command("Comby", function(opts)
		print("Comby: Range selected. " .. opts.line1 .. " " .. opts.line2)
		M.comby_range(opts.line1, opts.line2)
	end, { range = true })
end

function M.is_configured()
	return M.options ~= nil
end

-- Helper to write buffer range to a temporary file
local function write_range_to_tempfile(firstline, lastline)
	local lines = vim.api.nvim_buf_get_lines(0, firstline - 1, lastline, false)
	local temp_file = vim.fn.tempname()
	local f, err = io.open(temp_file, "w")
	if not f then
		vim.notify("Error creating temp file: " .. tostring(err), vim.log.levels.ERROR)
		return nil
	end
	f:write(table.concat(lines, "\n"))
	f:close()
	return temp_file
end

-- Helper to read content from a file
local function read_from_file(file_path)
	local f, err = io.open(file_path, "r")
	if not f then
		vim.notify("Error reading result from temp file: " .. tostring(err), vim.log.levels.ERROR)
		return nil
	end
	local content = f:read("*a")
	f:close()
	return content
end

-- Helper to apply new content to the buffer range
local function apply_to_range(firstline, lastline, new_content)
	local new_lines = vim.split(new_content, "\n")
	-- comby might add a trailing newline
	if #new_lines > 0 and new_lines[#new_lines] == "" then
		table.remove(new_lines)
	end
	vim.api.nvim_buf_set_lines(0, firstline - 1, lastline, false, new_lines)
end

local function setExtmark(bufnr, start_line, end_line, new_content)
	local ns = vim.api.nvim_create_namespace("CombyPreview")
	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)

	if not new_content then
		return
	end

	local new_lines = vim.split(new_content, "\n")
	if #new_lines > 0 and new_lines[#new_lines] == "" then
		table.remove(new_lines)
	end

	local virt_text = {}
	for i, line in ipairs(new_lines) do
		table.insert(virt_text, { line, "Comment" })
		if i < #new_lines then
			table.insert(virt_text, { "\n", "NonText" })
		end
	end

	-- local end_line_content = vim.api.nvim_buf_get_lines(bufnr, end_line - 1, end_line, false)[1]
	-- local end_col_val = #end_line_content

	vim.api.nvim_buf_set_extmark(bufnr, ns, start_line - 1, 0, {
		end_line = end_line - 1,
		-- end_col = end_col_val,
		hl_group = "DiffChange",
		virt_text = virt_text,
		virt_text_pos = "overlay",
	})
end

local function diff_to_text(diff)
	local result = vim.fn.system("patch --output=-", diff)
	-- __AUTO_GENERATED_PRINT_VAR_START__
	print([==[diff_to_text result:]==], vim.inspect(result)) -- __AUTO_GENERATED_PRINT_VAR_END__
	return result.stdout
end

-- Orchestrates the comby operation on a visual selection.
function M.comby_range(firstline, lastline)
	local bufnr = vim.api.nvim_get_current_buf()
	local selected_lines = vim.api.nvim_buf_get_lines(bufnr, firstline - 1, lastline, false)
	local selected_text = table.concat(selected_lines, "\n")
	local bufnr = vim.api.nvim_get_current_buf()

	-- local bufnr = vim.api.nvim_get_current_buf()
	-- local filetype = vim.bo[vim.api.nvim_buf_get_name(bufnr)].filetype
	local filetype = vim.bo.filetype

	local function on_accept(left_text, right_text)
		local match = left_text
		local rewrite = right_text

		local temp_file = write_range_to_tempfile(firstline, lastline)
		if not temp_file then
			return
		end

		-- Ensure cleanup of the temporary file
		local ok, err = pcall(function()
			local new_content = execute_comby(match, rewrite, temp_file)
			if new_content then
				apply_to_range(firstline, lastline, new_content)
			end
		end)

		vim.fn.delete(temp_file)

		if not ok then
			vim.notify("An unexpected error occurred in comby_range: " .. tostring(err), vim.log.levels.ERROR)
		end
	end

	local function on_change(left_text, right_text)
		local comby_result = comby_preview(left_text, right_text, selected_text, filetype)
		local new_content = diff_to_text(comby_result.diff)

		if not new_content then
			virt_replace.clear(bufnr)
			return
		end
		-- setExtmark(bufnr, firstline, lastline, new_content)
		local repl_lines = util.split_lines(new_content)
		if #repl_lines > 0 and repl_lines[#repl_lines] == "" then
			table.remove(repl_lines)
		end
		virt_replace.replace(bufnr, firstline - 1, lastline - 1, 0, repl_lines)
	end

	window.open_dual({
		left_text = selected_text,
		right_text = selected_text,
		filetype = filetype,
		on_accept = on_accept,
		on_change = on_change,
	})
end

M.options = nil
return M
