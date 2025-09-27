-- lua/my/dualfloat.lua
-- 2つのフローティングウィンドウで編集し、<C-s>で「完了」してテキストを取得できます。
-- :DualFloatOpen / :DualFloatClose / :DualFloatGrab {left|right}
-- Tab で左右のフォーカス切替、Esc でそのフロートだけ閉じる。

local M = {}
M._wins = {} -- {left=winid, right=winid, order={...}}
M._bufs = {} -- {left=bufid, right=bufid}
M._origin = nil -- {buf, lnum, col} 開いた時の元位置
M._on_accept = nil -- function(side, text, lines) ユーザ任意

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

local function side_of_win(win)
	if not win then
		return nil
	end
	if M._wins.left == win then
		return "left"
	end
	if M._wins.right == win then
		return "right"
	end
	return nil
end

local function read_buf(buf)
	if not (buf and vim.api.nvim_buf_is_valid(buf)) then
		return "", {}
	end
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	return table.concat(lines, "\n"), lines
end

local function cursor_screenpos()
	local pos = vim.fn.getpos(".") -- {bufnum, lnum, col, off}
	local lnum, col = pos[2], pos[3]
	local sp = vim.fn.screenpos(0, lnum, math.max(1, col))
	if sp.row == 0 then
		sp = vim.fn.screenpos(0, lnum, math.max(1, col + 1))
	end
	return sp.row, sp.col
end

local function make_float(buf, cfg)
	return vim.api.nvim_open_win(
		buf,
		false,
		vim.tbl_extend("force", {
			style = "minimal",
			border = "rounded",
			noautocmd = true,
			zindex = 60,
		}, cfg)
	)
end

-- ========= public: read/grab/accept =========
---@param side "left" | "right"
---@return string, string[]
function M.read(side) -- returns text, lines
	local buf = side == "left" and M._bufs.left or M._bufs.right
	return read_buf(buf)
end

function M.read_current_float() -- returns side, text, lines
	local win = vim.api.nvim_get_current_win()
	local side = side_of_win(win)
	if not side then
		return nil, "", {}
	end
	local text, lines = M.read(side)
	return side, text, lines
end

function M.update(side, text)
	local buf = side == "left" and M._bufs.left or M._bufs.right
	if buf and vim.api.nvim_buf_is_valid(buf) then
		local lines = split_lines(text)
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	end
end

-- ========= open/close/toggle =========
function M.close_both()
	close_if_valid(M._wins.left)
	close_if_valid(M._wins.right)
	M._wins = {}
	M._bufs = {}
	M._origin = nil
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

---@alias OnAccept fun(left_text: string, right_text: string): nil
---@alias OnChange fun(left_text: string, right_text: string): nil

---@type fun(opts: { left_text: string, right_text?: string, filetype: string, on_accept: OnAccept, on_change?: OnChange })
function M.open_dual(opts)
	opts = opts or {}
	M.close_both()
	M._on_accept = opts.on_accept

	local on_change = opts.on_change or function() end

	-- 元位置を記録（必要なら on_accept で使用）
	do
		local pos = vim.fn.getpos(".")
		M._origin = { buf = vim.api.nvim_get_current_buf(), lnum = pos[2], col = pos[3] }
	end

	local row, col = cursor_screenpos()
	local total_cols, total_lines = vim.o.columns, vim.o.lines
	local width = math.min(math.floor(total_cols * 0.28), 80)
	local height = math.min(12, total_lines - 4)
	local top_row = math.max(1, row - math.floor(height / 2) - height)
	local left_col = col - width - 2
	local right_col = col + 1
	local left_falls_off = left_col < 1
	local right_falls_off = (right_col + width) > total_cols

	if left_falls_off and not right_falls_off then
		left_col = math.max(1, col - math.floor(width / 2))
		top_row = math.min(top_row, total_lines - height - 1)
	elseif right_falls_off and not left_falls_off then
		right_col = math.max(1, total_cols - width - 1)
	elseif right_falls_off and left_falls_off then
		left_col = math.max(1, col - width - 1)
		right_col = math.min(total_cols - width - 1, col + 1)
		top_row = math.max(1, math.min(top_row, total_lines - height - 1))
	end

	local bufl = vim.api.nvim_create_buf(false, true)
	local bufr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_option(bufl, "bufhidden", "wipe")
	vim.api.nvim_buf_set_option(bufr, "bufhidden", "wipe")
	vim.api.nvim_buf_set_option(bufl, "filetype", opts.filetype)
	vim.api.nvim_buf_set_option(bufr, "filetype", opts.filetype)

	local left_lines = split_lines(opts.left_text or "")
	local right_lines = split_lines(opts.right_text or "")
	vim.api.nvim_buf_set_lines(bufl, 0, -1, false, left_lines)
	vim.api.nvim_buf_set_lines(bufr, 0, -1, false, right_lines)

	vim.api.nvim_buf_attach(bufl, false, {
		on_lines = function()
			local left_text, _ = read_buf(bufl)
			local right_text, _ = read_buf(bufr)
			on_change(left_text, right_text)
		end,
	})
	vim.api.nvim_buf_attach(bufr, false, {
		on_lines = function()
			local left_text, _ = read_buf(bufl)
			local right_text, _ = read_buf(bufr)
			on_change(left_text, right_text)
		end,
	})

	local left_win = make_float(bufl, {
		relative = "editor",
		anchor = "NW",
		row = top_row - 1,
		col = left_col - 1,
		width = width,
		height = height,
	})
	local right_win = make_float(bufr, {
		relative = "editor",
		anchor = "NW",
		row = top_row - 1,
		col = right_col - 1,
		width = width,
		height = height,
	})

	for _, w in ipairs({ left_win, right_win }) do
		pcall(vim.api.nvim_set_option_value, "winblend", 10, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "number", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "relativenumber", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "wrap", true, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "cursorline", false, { scope = "local", win = w })
		pcall(vim.api.nvim_set_option_value, "signcolumn", "no", { scope = "local", win = w })

		local buf = vim.api.nvim_win_get_buf(w)
		-- Esc: このフロートだけ閉じる
		vim.keymap.set("n", "<Esc>", function()
			if vim.api.nvim_get_current_win() == w then
				close_if_valid(w)
			end
		end, { buffer = buf, silent = true })
		-- Tab: 左右トグル
		vim.keymap.set("n", "<Tab>", M.toggle_focus, { buffer = buf, silent = true })
		-- <C-s>: 「完了」= テキスト取得 + デフォルト(レジスタ) or ユーザコールバック、閉じる
		vim.keymap.set("n", "q", function()
local left_text, _ = M.read("left")
			local right_text, _ = M.read("right")
			M.close_both()
			opts.on_accept(left_text, right_text)
		end, { buffer = buf, silent = true })
	end

	M._wins.left, M._wins.right = left_win, right_win
	M._wins.order = { left_win, right_win }
	M._bufs.left, M._bufs.right = bufl, bufr

	vim.api.nvim_set_current_win(right_win)
end

return M
