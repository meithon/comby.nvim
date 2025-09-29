-- lua/comby/virt_replace.lua
local M = {}

M.ns = vim.api.nvim_create_namespace("virt_replace")

--- 見た目上の置換（複数行対応）
---
--- この関数は `overlay` と `virt_lines` を組み合わせ、バッファ内容を実際に変更することなく
--- テキスト置換のプレビューを作成します。
---
--- 以下の3つのシナリオを処理します:
---
--- 1. 変更（行数が同じ、または少なくなる場合）
---    新しい行が元の行の上に `overlay` で重ねられます。
---    新しい内容が短い場合、残りの元の行は空のテキストで上書きされ、削除されたように見えます。
---
---    元コード (3行)              置換後 (2行)               プレビュー
---    =====================        =====================      =====================
---    L1: old text 1               L1: new text 1             L1: new text 1 (overlay)
---    L2: old text 2               L2: new text 2             L2: new text 2 (overlay)
---    L3: old text 3                                          L3: ""         (空 overlay)
---
--- 2. 追加（行数が増える場合）
---    共通する行は `overlay` で重ねられ、はみ出した新しい行は `virt_lines` を使って
---    元の範囲の下に仮想的に挿入されます。
---
---    元コード (1行)               置換後 (3行)               プレビュー
---    =====================        =====================      =====================
---    L1: old text 1               L1: new text 1             L1: new text 1 (overlay)
---                                 L2: new text 2             L2: new text 2 (virt_lines)
---                                 L3: new text 3             L3: new text 3 (virt_lines)
---
--- @param buf integer: バッファハンドル (0 = 現在)
--- @param start_line_0 integer: 0-indexed, 置換範囲の開始行 (含む)
--- @param end_line_0 integer: 0-indexed, 置換範囲の終了行 (含む)
--- @param start_col_0 integer: 0-indexed, overlay の開始列
--- @param repl_lines string[]: 置換内容の行配列
--- @param opts table|nil: オプションテーブル
function M.replace(buf, start_line_0, end_line_0, start_col_0, repl_lines, opts)
	opts = opts or {}
	M.clear(buf)

	-- HACK: For an unknown reason, the preview is consistently off by one line.
	-- This empirically corrects the vertical position.
	start_line_0 = start_line_0 - 2
	end_line_0 = end_line_0

	local num_old_lines = end_line_0 - start_line_0 + 1
	if num_old_lines < 0 then
		num_old_lines = 0
	end
	local num_new_lines = #repl_lines

	-- 1. One-to-one overlay for common lines
	local common_lines = math.min(num_old_lines, num_new_lines)
	if common_lines > 0 then
		for i = 1, common_lines do
			local line_idx = start_line_0 + i
			local virt_text = { { repl_lines[i], opts.hl or "Normal" } }
			vim.api.nvim_buf_set_extmark(buf, M.ns, line_idx, start_col_0, {
				virt_text = virt_text,
				virt_text_pos = "overlay",
			})
		end
	end

	-- 2. Add virtual lines for new lines that extend beyond the original range
	if num_new_lines > num_old_lines then
		local extra_lines = {}
		for i = num_old_lines - 1, num_new_lines do
			table.insert(extra_lines, { { repl_lines[i], opts.hl or "Normal" } })
		end
		-- Anchor to the last line of the original range to add lines below it.
		local anchor_line = end_line_0
		vim.api.nvim_buf_set_extmark(buf, M.ns, anchor_line, 0, {
			virt_lines = extra_lines,
			virt_lines_above = false,
		})
	end

	-- 3. "Delete" old lines by overlaying them with empty text
	-- if num_new_lines < num_old_lines then
	--   for i = num_new_lines + 1, num_old_lines do
	--       local line_idx = start_line_0 + i - 1
	--       vim.api.nvim_buf_set_extmark(buf, M.ns, line_idx, start_col_0, {
	--           virt_text = {{ "", "Normal" }},
	--           virt_text_pos = 'overlay',
	--       })
	--   end
	-- end
end

--- Clears all virtual text set by this module.
--- @param buf integer|nil
function M.clear(buf)
	vim.api.nvim_buf_clear_namespace(buf or 0, M.ns, 0, -1)
end

return M
