local M = {}

function M.split_lines(text)
	return vim.split(text, "\n", { plain = true, trimempty = false })
end

return M
