--!nonstrict

local M = {}

function M.sh(value)
	return "'" .. string.gsub(tostring(value), "'", "'\\''") .. "'"
end

return M
