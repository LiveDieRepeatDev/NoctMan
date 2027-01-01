--!nonstrict
-- Detect that pacman or yay finished a package transaction.
-- pacman and yay hold /var/lib/pacman/db.lck while installing or upgrading,
-- and they append the completed actions to /var/log/pacman.log.
-- Query commands such as checkupdates and yay -Qu do not write those records.

local M = {}

M.LOCK_PATH = "/var/lib/pacman/db.lck"
M.LOG_PATH = "/var/log/pacman.log"

function M.lockHeld(lockText)
	-- A missing lock reads as nil. An empty or unreadable lock still means the
	-- file was present when the service asked for it.
	return lockText ~= nil
end

function M.logGrew(previousSize, logText)
	if previousSize == nil or logText == nil then
		return false
	end
	return #logText > previousSize
end

function M.logShowsUpdate(logChunk)
	if logChunk == nil or logChunk == "" then
		return false
	end
	for line in string.gmatch(logChunk, "[^\r\n]+") do
		if string.find(line, "[ALPM] transaction completed", 1, true) then
			return true
		end
		if string.find(line, "[ALPM] upgraded ", 1, true) then
			return true
		end
		if string.find(line, "[ALPM] installed ", 1, true) then
			return true
		end
		if string.find(line, "[ALPM] removed ", 1, true) then
			return true
		end
		if string.find(line, "[ALPM] reinstalled ", 1, true) then
			return true
		end
		if string.find(line, "[ALPM] downgraded ", 1, true) then
			return true
		end
	end
	return false
end

-- previous: { lockHeld, logSize, logText }
-- current: { lockHeld, logText }
-- returns finished, nextState
function M.observe(previous, current)
	local logText = current.logText
	local logSize = 0
	if logText ~= nil then
		logSize = #logText
	end
	local nextState = {
		lockHeld = current.lockHeld == true,
		logSize = logSize,
		logText = logText,
	}
	if previous == nil then
		return false, nextState
	end

	local finished = false
	if previous.lockHeld and not nextState.lockHeld then
		finished = true
	end
	if M.logGrew(previous.logSize, logText) then
		local chunk = logText
		if previous.logSize ~= nil and previous.logSize > 0 then
			chunk = string.sub(logText, previous.logSize + 1)
		end
		if M.logShowsUpdate(chunk) then
			finished = true
		end
	end
	return finished, nextState
end

return M
