--!nonstrict
-- Bar widget: count, idle/checking/error/offline states, hover tooltip with the
-- update count, and click actions. Checks themselves run in the service.

local quote = require("./lib/quote.luau")

local PANEL_ID = "caleb/pacman-updates:panel"
local STATE_KEY = "pacman_updates"
local REQUEST_KEY = "pacman_request"

local snapshot = noctalia.state.get(STATE_KEY)

local function request(action, extra)
	local prev = noctalia.state.get(REQUEST_KEY)
	local nonce = (type(prev) == "table" and tonumber(prev.nonce) or 0) + 1
	local payload = extra or {}
	payload.nonce = nonce
	payload.action = action
	noctalia.state.set(REQUEST_KEY, payload)
end

local function openTerminal()
	local dir = noctalia.pluginDir()
	if dir == nil then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
		return
	end
	local script = dir .. "/open-pacman.sh"
	local launched = noctalia.runInTerminal("sh " .. quote.sh(script))
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
	end
end

local function statusLabel()
	if snapshot == nil then
		return noctalia.tr("status.idle")
	end
	local phase = snapshot.phase
	if phase == "checking" then
		return noctalia.tr("status.checking")
	elseif phase == "offline" then
		return noctalia.tr("status.offline")
	elseif phase == "error" then
		return snapshot.error or noctalia.tr("status.error")
	elseif phase == "ready" then
		if (snapshot.count or 0) > 0 then
			return noctalia.trp("status.updates", snapshot.count)
		end
		return noctalia.tr("status.uptodate")
	end
	return noctalia.tr("status.idle")
end

local function countValue()
	if snapshot == nil then
		return "—"
	end
	if snapshot.phase == "ready" then
		return tostring(snapshot.count or 0)
	end
	if snapshot.phase == "checking" then
		return "…"
	end
	if snapshot.phase == "offline" then
		return "—"
	end
	if snapshot.phase == "error" then
		return "!"
	end
	return "—"
end

local function render()
	local glyph = noctalia.getConfig("glyph") or "package"
	local showCount = noctalia.getConfig("show_count") ~= false
	local phase = snapshot ~= nil and snapshot.phase or "idle"
	local count = snapshot ~= nil and (snapshot.count or 0) or 0

	barWidget.setGlyph(glyph)

	if phase == "error" then
		barWidget.setGlyph("alert-triangle")
		barWidget.setGlyphColor("error")
		barWidget.setText(showCount and "!" or "")
	elseif phase == "checking" then
		barWidget.setGlyph("refresh")
		barWidget.setGlyphColor("secondary")
		barWidget.setText(showCount and "…" or "")
	elseif phase == "offline" then
		barWidget.setGlyph("cloud-off")
		barWidget.setGlyphColor("on_surface_variant")
		barWidget.setText(showCount and "—" or "")
	elseif phase == "ready" and count > 0 then
		barWidget.setGlyph(glyph)
		barWidget.setGlyphColor("primary")
		barWidget.setText(showCount and tostring(count) or "")
	elseif phase == "ready" then
		-- Zero updates: box with a check, and no 0 beside the glyph.
		barWidget.setGlyph("square-check")
		barWidget.setGlyphColor("on_surface")
		barWidget.setText("")
	else
		barWidget.setGlyph(glyph)
		barWidget.setGlyphColor("on_surface")
		barWidget.setText(showCount and "—" or "")
	end

	local rows = {
		{ key = noctalia.tr("tooltip.count"), value = countValue() },
		{ key = noctalia.tr("tooltip.status"), value = statusLabel() },
	}
	if snapshot ~= nil and snapshot.checkedAtMs ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.checked"),
			value = noctalia.formatTime("{:%Y-%m-%d %H:%M}", math.floor(snapshot.checkedAtMs / 1000)),
		})
	end
	if snapshot ~= nil and snapshot.intervalHours ~= nil then
		table.insert(rows, {
			key = noctalia.tr("tooltip.interval"),
			value = noctalia.trp("panel.interval_hours", snapshot.intervalHours),
		})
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

function update()
	render()
end

function onClick()
	local action = noctalia.getConfig("click_action") or "open_panel"
	if action == "open_terminal" then
		openTerminal()
	elseif action == "check_now" then
		request("check")
	else
		noctalia.togglePanel(PANEL_ID)
	end
end

function onRightClick()
	request("check")
end

noctalia.setUpdateInterval(1000)
render()
