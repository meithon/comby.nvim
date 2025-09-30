local window = require("comby.window")
local virt_replace = require("comby.virt_replace")
local util = require("comby.util")
local history = require("comby.history")

local M = {}

local default_options = {
	keymaps = {
		["<Esc>"] = "close",
		["<Tab>"] = "toggle_focus",
		["<CR>"] = "accept",
		["q"] = "close",
		["<C-J>"] = "next_history",
		["<C-K>"] ="prev_history",
	},
}

local function with_defaults(options)
	return vim.tbl_deep_extend("force", default_options, options or {})
end

local function shell_escape(str)
	return "'" .. string.gsub(str, "'", "'' '") .. "'"
end

local function comby_preview(match, rewrite, content)
	if rewrite == "" then
		vim.notify("Comby: rewrite is empty", vim.log.levels.INFO)
		return nil
	end

	local escaped_match = shell_escape(match)
	local escaped_rewrite = shell_escape(rewrite)

	local command = string.format("comby %s %s -stdin -stdout -matcher .generic", escaped_match, escaped_rewrite)
	local result = vim.fn.system(command, content)

	if result and result:match("no matches") then
		vim.notify("Comby: No matches found.", vim.log.levels.INFO)
		return nil
	end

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

	if not result or result == "" then
		vim.notify("Comby: No matches found.", vim.log.levels.INFO)
		return nil
	end

	return result
end

function M.history_next()
	local item = history.next()
	if item then
		window.restore(item.match, item.rewrite)
	end
end

function M.history_prev()
	local item = history.prev()
	if item then
		window.restore(item.match, item.rewrite)
	end
end

function M.setup(options)
	M.options = with_defaults(options)
	window.set_keymaps(M.options.keymaps)

	vim.api.nvim_create_user_command("Comby", function(opts)
		M.comby_range(opts.line1, opts.line2)
	end, { range = true })

	vim.api.nvim_create_user_command("CombyHistory", function()
		local history_list = history.get_list()
		if #history_list == 0 then
			vim.notify("Comby: No history found.", vim.log.levels.INFO)
			return
		end

		local items = {}
		for i, item in ipairs(history_list) do
			table.insert(items, string.format("[%d] match: %s, rewrite: %s", i, item.match, item.rewrite))
		end

		vim.ui.select(items, { prompt = "Select a comby history:" }, function(choice)
			if not choice then
				return
			end

			local index = tonumber(string.match(choice, "%%[(%%%d+)%%]"))
			if not index then
				return
			end

			local selected_history = history.get_by_index(index)
			if not selected_history then
				return
			end

			history.set_index(index)
			window.restore(selected_history.match, selected_history.rewrite)
		end)
	end, {})

	vim.api.nvim_create_user_command("CombyHistoryNext", M.history_next, {})
	vim.api.nvim_create_user_command("CombyHistoryPrev", M.history_prev, {})
end



function M.comby_range(firstline, lastline)
	local bufnr = vim.api.nvim_get_current_buf()
	local selected_lines = vim.api.nvim_buf_get_lines(bufnr, firstline - 1, lastline, false)
	local selected_text = table.concat(selected_lines, "\n")
	local filetype = vim.bo.filetype

	local start_pos = vim.fn.getpos("'<")
	local end_pos = vim.fn.getpos("'>")
	local preview_pos = {
		start_line = start_pos[2],
		start_col = start_pos[3],
		end_line = end_pos[2],
		end_col = end_pos[3],
	}

local function apply_to_range(firstline, lastline, new_content)
	local new_lines = vim.split(new_content, "\n")
	if #new_lines > 0 and new_lines[#new_lines] == "" then
		table.remove(new_lines)
	end
	vim.api.nvim_buf_set_lines(bufnr, firstline - 1, lastline, false, new_lines)
end

	local function on_accept(match_text, rewrite_text)
		local comby_result = comby_preview(match_text, rewrite_text, selected_text)
		if comby_result then
			history.add({ match = match_text, rewrite = rewrite_text })
			apply_to_range(firstline, lastline, comby_result)
		end
		virt_replace.clear(bufnr)
	end

	local function on_change(match_text, rewrite_text)
		local comby_result = comby_preview(match_text, rewrite_text, selected_text)
		if not comby_result then
			return
		end
		local new_content = comby_result

		if not new_content then
			virt_replace.clear(bufnr)
			return
		end
		local repl_lines = util.split_lines(new_content)
		if #repl_lines > 0 and repl_lines[#repl_lines] == "" then
			table.remove(repl_lines)
		end
		-- virt_replace.replace(bufnr, firstline - 1, lastline - 1, 0, repl_lines)
		window.update_preview(new_content)
	end

	window.open_interactive({
		match_text = selected_text,
		rewrite_text = selected_text,
		filetype = filetype,
		preview_pos = preview_pos,
		on_accept = on_accept,
		on_change = on_change,
		on_close = function()
			virt_replace.clear(bufnr)
		end,
	})
end

M.options = nil
return M
