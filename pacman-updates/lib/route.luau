--!nonstrict
-- Cheap local connectivity hint from /proc/net/route.
-- Destination 00000000 is the default route; Flags bit 0 is UP.

local M = {}

function M.hasDefaultRoute(routeText)
	if routeText == nil or routeText == "" then
		return false
	end
	local first = true
	for line in string.gmatch(routeText, "[^\r\n]+") do
		if first then
			first = false
		else
			local dest, flags = string.match(line, "^%S+%s+(%S+)%s+%S+%s+(%S+)")
			if dest == "00000000" then
				local n = tonumber(flags, 16)
				if n == nil then
					return true
				end
				if n % 2 == 1 then
					return true
				end
			end
		end
	end
	return false
end

return M
