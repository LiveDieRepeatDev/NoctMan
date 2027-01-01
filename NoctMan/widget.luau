--!nonstrict
-- Combined bar widget: pacman and AUR update state on one icon. Hover shows
-- both counts. Left click opens the shared panel. Checks run in the service.

local display = require("./lib/display.luau")

local PANEL_ID = "caleb/pacman-updates:panel"
local STATE_KEY = "pacman_updates"
local AUR_STATE_KEY = "aur_updates"
local REQUEST_KEY = "pacman_request"
local UPDATE_STATE_KEY = "noctman_self_update"

local snapshot = noctalia.state.get(STATE_KEY)
local aurSnapshot = noctalia.state.get(AUR_STATE_KEY)
local updateSnapshot = noctalia.state.get(UPDATE_STATE_KEY)

local function request(action, extra)
	local prev = noctalia.state.get(REQUEST_KEY)
	local nonce = (type(prev) == "table" and tonumber(prev.nonce) or 0) + 1
	local payload = extra or {}
	payload.nonce = nonce
	payload.action = action
	noctalia.state.set(REQUEST_KEY, payload)
end

local function statusLabel(current, updatesKey, uptodateKey)
	if current == nil then
		return noctalia.tr("status.idle")
	end
	local phase = current.phase
	if phase == "checking" then
		return noctalia.tr("status.checking")
	elseif phase == "offline" then
		return noctalia.tr("status.offline")
	elseif phase == "error" then
		return current.error or noctalia.tr("status.error")
	elseif phase == "ready" then
		if (current.count or 0) > 0 then
			return noctalia.trp(updatesKey, current.count)
		end
		return noctalia.tr(uptodateKey)
	end
	return noctalia.tr("status.idle")
end

local function countValue(current)
	if current == nil then
		return "—"
	end
	if current.phase == "ready" then
		return tostring(current.count or 0)
	end
	if current.phase == "checking" then
		return "…"
	end
	if current.phase == "offline" then
		return "—"
	end
	if current.phase == "error" then
		return "!"
	end
	return "—"
end

local function render()
	local glyph = noctalia.getConfig("glyph") or "package"
	local showCount = noctalia.getConfig("show_count") ~= false
	local icon, color = display.glyph(snapshot, aurSnapshot, glyph)
	local text = display.barText(snapshot, aurSnapshot, showCount)

	barWidget.setGlyph(icon)
	barWidget.setGlyphColor(color)
	if display.bothClear(snapshot, aurSnapshot) then
		-- Zero updates on both sides: box with a check, and no 0 beside the glyph.
		barWidget.setGlyph("square-check")
		barWidget.setGlyphColor("on_surface")
		barWidget.setText("")
	else
		barWidget.setText(text)
	end

	local rows = {
		{ key = noctalia.tr("tooltip.count"), value = countValue(snapshot) },
		{ key = noctalia.tr("tooltip.aur_count"), value = countValue(aurSnapshot) },
		{ key = noctalia.tr("tooltip.status"), value = statusLabel(snapshot, "status.updates", "status.uptodate") },
		{ key = noctalia.tr("tooltip.aur_status"), value = statusLabel(aurSnapshot, "status.aur_updates", "status.aur_uptodate") },
	}
	local checkedAt = nil
	if snapshot ~= nil and snapshot.checkedAtMs ~= nil then
		checkedAt = snapshot.checkedAtMs
	end
	if aurSnapshot ~= nil and aurSnapshot.checkedAtMs ~= nil then
		if checkedAt == nil or aurSnapshot.checkedAtMs > checkedAt then
			checkedAt = aurSnapshot.checkedAtMs
		end
	end
	if checkedAt ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.checked"),
			value = noctalia.formatTime("{:%Y-%m-%d %H:%M}", math.floor(checkedAt / 1000)),
		})
	end
	if snapshot ~= nil and snapshot.intervalHours ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.interval"),
			value = noctalia.trp("panel.interval_hours", snapshot.intervalHours),
		})
	end
	if type(updateSnapshot) == "table" and updateSnapshot.available == true then
		table.insert(rows, { key = noctalia.tr("tooltip.self_update"), value = noctalia.tr("panel.self_update_available") })
	end
	table.insert(rows, { key = "", value = noctalia.tr("tooltip.hint") })
	barWidget.setTooltip(rows)
end

noctalia.state.watch(STATE_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

noctalia.state.watch(AUR_STATE_KEY, function(value)
	if type(value) == "table" then
		aurSnapshot = value
		render()
	end
end)

noctalia.state.watch(UPDATE_STATE_KEY, function(value)
	if type(value) == "table" then
		updateSnapshot = value
		render()
	end
end)

function update()
	render()
end

function onClick()
	local action = noctalia.getConfig("click_action") or "open_panel"
	if action == "check_now" then
		request("check")
	else
		-- Combined widget: never guess pacman vs yay. Open the panel so the
		-- user can choose which update to launch.
		noctalia.togglePanel(PANEL_ID)
	end
end

function onRightClick()
	request("check")
end

noctalia.setUpdateInterval(1000)
render()
