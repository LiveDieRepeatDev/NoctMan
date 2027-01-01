--!nonstrict
-- Combined bar-widget presentation for pacman and AUR update state.

local M = {}

local function countOf(snapshot)
	if snapshot == nil then
		return 0
	end
	return tonumber(snapshot.count) or 0
end

local function phaseOf(snapshot)
	if snapshot == nil then
		return "idle"
	end
	return snapshot.phase or "idle"
end

function M.sideReadyClear(snapshot)
	return phaseOf(snapshot) == "ready" and countOf(snapshot) == 0
end

function M.bothClear(pacman, aur)
	return M.sideReadyClear(pacman) and M.sideReadyClear(aur)
end

function M.sideToken(snapshot, showCount)
	local phase = phaseOf(snapshot)
	if phase == "checking" then
		return "…"
	end
	if phase == "offline" then
		return "—"
	end
	if phase == "error" then
		return "!"
	end
	if phase == "ready" then
		local count = countOf(snapshot)
		if count == 0 then
			return "✓"
		end
		if showCount == false then
			return "•"
		end
		return tostring(count)
	end
	return "—"
end

-- Combined caption such as "3 · ✓" or "✓ · 2". Empty when both sides are clear
-- so the checked-box zero state can stand alone.
function M.barText(pacman, aur, showCount)
	if M.bothClear(pacman, aur) then
		return ""
	end
	if showCount == false then
		local pacmanPending = phaseOf(pacman) == "ready" and countOf(pacman) > 0
		local aurPending = phaseOf(aur) == "ready" and countOf(aur) > 0
		if pacmanPending or aurPending then
			return ""
		end
	end
	return M.sideToken(pacman, showCount) .. " · " .. M.sideToken(aur, showCount)
end

function M.glyph(pacman, aur, idleGlyph)
	local pacmanPhase = phaseOf(pacman)
	local aurPhase = phaseOf(aur)
	if pacmanPhase == "error" or aurPhase == "error" then
		return "alert-triangle", "error"
	end
	if pacmanPhase == "checking" or aurPhase == "checking" then
		return "refresh", "secondary"
	end
	if pacmanPhase == "offline" and aurPhase == "offline" then
		return "cloud-off", "on_surface_variant"
	end
	if M.bothClear(pacman, aur) then
		return "square-check", "on_surface"
	end
	if (pacmanPhase == "ready" and countOf(pacman) > 0) or (aurPhase == "ready" and countOf(aur) > 0) then
		return idleGlyph or "package", "primary"
	end
	return idleGlyph or "package", "on_surface"
end

return M
