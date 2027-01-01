--!nonstrict
-- Sequential update checks: the pacman check must finish before the yay check
-- starts. Startup, the scheduled interval, and the recheck after pacman or yay
-- finishes all use this order.

local M = {}

function M.new()
	return {
		pacman = "idle",
		yay = "idle",
	}
end

function M.busy(state)
	if state == nil then
		return false
	end
	return state.pacman == "running" or state.yay == "running"
end

-- Returns "pacman" when a new cycle may start, otherwise nil.
function M.start(state)
	if M.busy(state) then
		return nil
	end
	state.pacman = "running"
	state.yay = "waiting"
	return "pacman"
end

-- Call only after the pacman check has finished (success or failure).
-- Returns "yay" so the caller can start the AUR check.
function M.pacmanFinished(state)
	if state.pacman ~= "running" then
		return nil
	end
	state.pacman = "done"
	if state.yay ~= "waiting" then
		return nil
	end
	state.yay = "running"
	return "yay"
end

function M.yayFinished(state)
	if state.yay ~= "running" then
		return false
	end
	state.yay = "done"
	return true
end

function M.canStartYay(state)
	return state ~= nil and state.pacman == "done" and state.yay == "waiting"
end

-- Retry only the AUR check after pacman already succeeded. Does not start yay
-- while a pacman check is still running.
function M.startAurRetry(state)
	if M.busy(state) then
		return nil
	end
	state.pacman = "done"
	state.yay = "running"
	return "yay"
end

M.AUR_RETRY_LIMIT = 3
M.AUR_RETRY_BASE_MS = 30000

function M.aurRetryDelayMs(attempt)
	local n = tonumber(attempt) or 1
	if n < 1 then
		n = 1
	end
	return M.AUR_RETRY_BASE_MS * (2 ^ (n - 1))
end

function M.shouldRetryAur(opts)
	if opts == nil or opts.busy == true or opts.pacmanOk ~= true or opts.aurOk == true then
		return false
	end
	if opts.aurFailed ~= true then
		return false
	end
	local err = opts.aurError or ""
	if string.find(err, "not found", 1, true) ~= nil then
		return false
	end
	local attempts = tonumber(opts.attempts) or 0
	if attempts >= M.AUR_RETRY_LIMIT then
		return false
	end
	if opts.nowMs ~= nil and opts.nextRetryMs ~= nil and opts.nowMs < opts.nextRetryMs then
		return false
	end
	return true
end

return M
