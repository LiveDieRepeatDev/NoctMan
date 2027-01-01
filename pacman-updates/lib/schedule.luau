--!nonstrict
-- Decide when a pacman update check should run.
-- Defaults: check when connectivity returns, and at least twice a day (every 12 hours).
-- The interval is configurable from 1 to 12 hours so the twice-daily floor stays in place.

local M = {}

M.MIN_HOURS = 1
M.MAX_HOURS = 12
M.DEFAULT_HOURS = 12

function M.clampHours(hours)
	local n = tonumber(hours)
	if n == nil then
		n = M.DEFAULT_HOURS
	end
	n = math.floor(n)
	if n < M.MIN_HOURS then
		n = M.MIN_HOURS
	end
	if n > M.MAX_HOURS then
		n = M.MAX_HOURS
	end
	return n
end

function M.intervalMs(hours)
	return M.clampHours(hours) * 60 * 60 * 1000
end

-- opts:
--   online, checking, force, becameOnline
--   lastSuccessMs (nil if never succeeded)
--   nowMs, intervalMs
-- returns shouldCheck, reason
function M.shouldCheck(opts)
	if opts.checking then
		return false, "busy"
	end
	if not opts.online then
		return false, "offline"
	end
	if opts.force then
		return true, "forced"
	end
	if opts.becameOnline then
		return true, "connectivity"
	end
	if opts.lastSuccessMs == nil then
		return true, "startup"
	end
	if (opts.nowMs - opts.lastSuccessMs) >= opts.intervalMs then
		return true, "interval"
	end
	return false, "wait"
end

return M
