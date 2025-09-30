local history = require("comby.history")
-- lua/comby/window.lua
-- 3つのフローティングウィンドウ（match, rewrite, preview）を管理します。
local M = {}
M._wins = {} -- {match=winid, rewrite=winid, preview=winid, order={...}}
M._bufs = {} -- {match=bufid, rewrite=bufid, preview=bufid}
M._origin = nil -- {buf, lnum, col} 開いた時の元位置
M._on_accept = nil -- function(match_text: string, rewrite_text: string)
M._keymaps = {}

M._closing = false

local function split_lines(text)
	return vim.split(text, "\n", { plain = true, trimempty = false })
end

-- ========= utils =========
local function close_if_valid(win)
	if win and vim.api.nvim_win_is_valid(win) then
		local buf = vim.api.nvim_win_get_buf(win)
		pcall(vim.api.nvim_win_close, win, true)
		if buf and vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_option(buf, "buftype") == "nofile" then
			pcall(vim.api.nvim_buf_delete, buf, { force = true })
		end
	end
end

local function read_buf(buf)
	if not (buf and vim.api.nvim_buf_is_valid(buf)) then
		return "", {}
	end
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	return table.concat(lines, "\n"), lines
end

local function make_float(buf, cfg)
	return vim.api.nvim_open_win(
		buf,
		false,
		vim.tbl_extend("force", {
			style = "minimal",
			border = "rounded",
			noautocmd = true,
			zindex = 1,
		}, cfg)
	)
end

-- ========= public: read/update/close/focus =========
---@param name "match" | "rewrite"
---@return string, string[]
function M.read(name) -- returns text, lines
	local buf = M._bufs[name]
	return read_buf(buf)
end

function M.update_preview(text)
	vim.schedule(function()
		local buf = M._bufs.preview
		if buf and vim.api.nvim_buf_is_valid(buf) then
			local lines = split_lines(text)
			vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		end
	end)
end

function M.close_all()
	if M._closing then
		return
	end
	M._closing = true

	close_if_valid(M._wins.match)
	close_if_valid(M._wins.rewrite)
	close_if_valid(M._wins.preview)
	M._wins = {}
	M._bufs = {}
	M._origin = nil

	if M._augroup_id then
		vim.api.nvim_del_augroup_by_id(M._augroup_id)
		M._augroup_id = nil
	end

	M._closing = false
end

function M.toggle_focus()
	local order = M._wins.order or {}
	if #order == 0 then
		return
	end
	local cur = vim.api.nvim_get_current_win()
	local idx = 1
	for i, w in ipairs(order) do
		if w == cur then
			idx = i
			break
		end
	end
	local nexti = (idx % #order) + 1
	local target = order[nexti]
	if target and vim.api.nvim_win_is_valid(target) then
		vim.api.nvim_set_current_win(target)
	end
end

function M.set_keymaps(keymaps)
	if not keymaps then
		return
	end
	M._keymaps = vim.tbl_deep_extend("force", M._keymaps, keymaps)
end

---@alias OnAccept fun(match_text: string, rewrite_text: string): nil
---@alias OnChange fun(match_text: string, rewrite_text: string): nil
---@alias OnClose fun(): nil

---@type fun(opts: { match_text: string, rewrite_text?: string, filetype: string, on_accept: OnAccept, on_change?: OnChange, on_close?: OnClose })
function M.open_interactive(opts)
	opts = opts or {}
	M.close_all()
	M._on_accept = opts.on_accept

	local on_change = opts.on_change or function() end

	-- Store original position
	do
		local pos = vim.fn.getpos(".")
		M._origin = { buf = vim.api.nvim_get_current_buf(), lnum = pos[2], col = pos[3] }
	end

	local total_cols, total_lines = vim.o.columns, vim.o.lines
	local width = math.floor(total_cols * 0.45)
	local height = math.floor(total_lines * 0.25)
	local top_row = total_lines - height * 2 - 5

	-- Create buffers
	local buf_match = vim.api.nvim_create_buf(false, true)
	local buf_rewrite = vim.api.nvim_create_buf(false, true)
	local buf_preview = vim.api.nvim_create_buf(false, true)

	for _, buf in pairs({ buf_match, buf_rewrite, buf_preview }) do
		vim.api.nvim_buf_set_option(buf, "bufhidden", "wipe")
		vim.api.nvim_buf_set_option(buf, "filetype", opts.filetype)
	end
	vim.api.nvim_buf_set_option(buf_preview, "readonly", false)

	-- Set initial text
	vim.api.nvim_buf_set_lines(buf_match, 0, -1, false, split_lines(opts.match_text or ""))
	vim.api.nvim_buf_set_lines(buf_rewrite, 0, -1, false, split_lines(opts.rewrite_text or ""))

	local prev_match_text = ""
	local prev_rewrite_text = ""

	local function on_match_lines_changed()
		local match_text, _ = read_buf(buf_match)
		local rewrite_text, _ = read_buf(buf_rewrite)

		if prev_match_text == prev_rewrite_text then
			print("overwrite")
			rewrite_text = match_text
			if prev_rewrite_text ~= rewrite_text then
				vim.schedule(function()
					vim.api.nvim_buf_set_lines(buf_rewrite, 0, -1, false, split_lines(rewrite_text))
				end)
			end
		end

		prev_match_text = match_text
		prev_rewrite_text = rewrite_text

		on_change(match_text, rewrite_text)
	end

	local function on_rewrite_lines_changed()
		local match_text, _ = read_buf(buf_match)
		local rewrite_text, _ = read_buf(buf_rewrite)

		prev_match_text = match_text
		prev_rewrite_text = rewrite_text

		on_change(match_text, rewrite_text)
	end

	vim.api.nvim_buf_attach(buf_match, false, { on_lines = on_match_lines_changed })
	vim.api.nvim_buf_attach(buf_rewrite, false, { on_lines = on_rewrite_lines_changed })

	-- Create windows
	local win_match = make_float(buf_match, {
		relative = "editor",
		anchor = "SW",
		row = total_lines - height - 2,
		col = 1,
		width = width,
		height = height,
		title = "Match Template",
	})
	local win_rewrite = make_float(buf_rewrite, {
		relative = "editor",
		anchor = "SW",
		row = total_lines - height - 2,
		col = width + 3,
		width = width,
		height = height,
		title = "Rewrite Template",
	})
	local win_preview = make_float(buf_preview, {
		relative = "editor",
		anchor = "NW",
		row = 1,
		col = 1,
		width = total_cols - 2,
		height = top_row - 2,
		title = "Preview",
	})

	local commands = {
		["close"] = function()
			M.close_all()
			opts.on_close()
		end,
		["toggle_focus"] = function()
			M.toggle_focus()
		end,
		["accept"] = function()
			local match_text, _ = M.read("match")
			local rewrite_text, _ = M.read("rewrite")
			opts.on_accept(match_text, rewrite_text)
			M.close_all()
			opts.on_close()
		end,
		["next_history"] = function()
			local item = history.temp_next()
			if item then
				M.restore(item.match, item.rewrite)
			end
		end,
		["prev_history"] = function()
			local item = history.temp_prev()
			if item then
				M.restore(item.match, item.rewrite)
			end
		end,
	}

	-- Configure windows
	for _, w in ipairs({ win_match, win_rewrite, win_preview }) do
		pcall(vim.api.nvim_set_option_value, "winblend", 10, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "number", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "relativenumber", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "wrap", true, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "cursorline", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "signcolumn", "no", { scope = "local", win = w })

		local buf = vim.api.nvim_win_get_buf(w)
		for key, value in pairs(M._keymaps) do
			local cmd = nil
			if type(value) == "function" then
				cmd = value
			elseif type(value) == "string" then
				cmd = commands[value]
			end
			if cmd == nil then
				return
			end
			vim.keymap.set("n", key, cmd, { buffer = buf, silent = true })
		end
	end

	M._augroup_id = vim.api.nvim_create_augroup("CombyWindow", { clear = true })
	vim.api.nvim_create_autocmd("BufWipeout", {
		group = M._augroup_id,
		buffer = buf_match,
		callback = function()
			M.close_all()
		end,
	})

	M._wins = { match = win_match, rewrite = win_rewrite, preview = win_preview, order = { win_match, win_rewrite } }
	M._bufs = { match = buf_match, rewrite = buf_rewrite, preview = buf_preview }

	vim.api.nvim_set_current_win(win_rewrite)
end

function M.restore(match_text, rewrite_text)
	vim.schedule(function()
		local buf_match = M._bufs.match
		if buf_match and vim.api.nvim_buf_is_valid(buf_match) then
			local lines = split_lines(match_text)
			vim.api.nvim_buf_set_lines(buf_match, 0, -1, false, lines)
		end

		local buf_rewrite = M._bufs.rewrite
		if buf_rewrite and vim.api.nvim_buf_is_valid(buf_rewrite) then
			local lines = split_lines(rewrite_text)
			vim.api.nvim_buf_set_lines(buf_rewrite, 0, -1, false, lines)
		end
	end)
end

return M

