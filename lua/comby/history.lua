-- lua/comby/history.lua
local M = {}

-- This is for persistent history (as per original design)
local history = {}
local history_index = 0

-- This is for temporary session history
local temp_history = {}
local temp_history_index = 0
local programmatic_change = false

function M.is_programmatic_change()
	return programmatic_change
end

function M.set_programmatic_change(val)
	programmatic_change = val
end

function M.clear_temp()
	temp_history = {}
	temp_history_index = 0
end

function M.add_temp(item)
	if M.is_programmatic_change() then
		return
	end

	-- If we are in the middle of history and the user has made an edit,
	-- create a new branch by truncating the future history.
	if temp_history_index < #temp_history then
		temp_history = vim.list_slice(temp_history, 1, temp_history_index)
	end

	-- Avoid adding consecutive duplicates
	local last_entry = temp_history[#temp_history]
	if last_entry and last_entry.match == item.match and last_entry.rewrite == item.rewrite then
		return
	end

	table.insert(temp_history, item)
	temp_history_index = #temp_history
end

function M.temp_next()
	if temp_history_index < #temp_history then
		temp_history_index = temp_history_index + 1
		return temp_history[temp_history_index]
	end
	return nil -- at the end
end

function M.temp_prev()
	if temp_history_index > 1 then
		temp_history_index = temp_history_index - 1
		return temp_history[temp_history_index]
	end
	return nil -- at the top
end


-- Original persistent history functions
function M.add(item)
	table.insert(history, item)
	history_index = #history
end

function M.next()
	if #history == 0 then
		return nil
	end
	history_index = history_index + 1
	if history_index > #history then
		history_index = 1
	end
	return history[history_index]
end

function M.prev()
	if #history == 0 then
		return nil
	end
	history_index = history_index - 1
	if history_index < 1 then
		history_index = #history
	end
	return history[history_index]
end

function M.get_list()
	return history
end

function M.get_by_index(index)
	return history[index]
end

function M.set_index(index)
	if index >= 1 and index <= #history then
		history_index = index
	end
end

return M