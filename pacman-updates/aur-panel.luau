--!nonstrict
-- AUR status and settings panel: interval, check now, open a terminal and start
-- interactive yay for AUR packages. Does not write host config.

local quote = require("./lib/quote.luau")
local schedule = require("./lib/schedule.luau")

local STATE_KEY = "aur_updates"
local REQUEST_KEY = "aur_request"

local INTERVALS = { 1, 2, 3, 4, 6, 8, 12 }
local snapshot = noctalia.state.get(STATE_KEY)
local closeButton = true

local function request(action, extra)
	local prev = noctalia.state.get(REQUEST_KEY)
	local nonce = (type(prev) == "table" and tonumber(prev.nonce) or 0) + 1
	local payload = extra or {}
	payload.nonce = nonce
	payload.action = action
	noctalia.state.set(REQUEST_KEY, payload)
end

local function intervalIndex(hours)
	local clamped = schedule.clampHours(hours)
	for i, value in ipairs(INTERVALS) do
		if value == clamped then
			return i - 1
		end
	end
	local best = 1
	local bestDelta = math.abs(INTERVALS[1] - clamped)
	for i, value in ipairs(INTERVALS) do
		local delta = math.abs(value - clamped)
		if delta < bestDelta then
			best = i
			bestDelta = delta
		end
	end
	return best - 1
end

local function intervalLabels()
	local labels = {}
	for _, hours in ipairs(INTERVALS) do
		table.insert(labels, noctalia.trp("panel.interval_hours", hours))
	end
	return labels
end

local function statusLabel()
	if snapshot == nil then
		return noctalia.tr("status.idle")
	end
	if snapshot.phase == "checking" then
		return noctalia.tr("status.checking")
	elseif snapshot.phase == "offline" then
		return noctalia.tr("status.offline")
	elseif snapshot.phase == "error" then
		return snapshot.error or noctalia.tr("status.error")
	elseif snapshot.phase == "ready" then
		if (snapshot.count or 0) > 0 then
			return noctalia.trp("status.aur_updates", snapshot.count)
		end
		return noctalia.tr("status.aur_uptodate")
	end
	return noctalia.tr("status.idle")
end

local function openTerminal()
	local dir = noctalia.pluginDir()
	if dir == nil then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
		return
	end
	local launched = noctalia.runInTerminal("sh " .. quote.sh(dir .. "/open-yay.sh"))
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
	end
end

local function render()
	local hours = snapshot ~= nil and snapshot.intervalHours or schedule.DEFAULT_HOURS
	local count = snapshot ~= nil and (snapshot.count or 0) or 0
	local header = {
		ui.label({ text = noctalia.tr("panel.title"), fontSize = 16, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
	}
	if closeButton then
		table.insert(header, ui.button({ glyph = "close", onClick = "onCloseClicked" }))
	end

	local packageRows = {}
	if snapshot ~= nil and type(snapshot.packages) == "table" and #snapshot.packages > 0 then
		for _, pkg in ipairs(snapshot.packages) do
			local value = pkg.line or pkg.name
			if pkg.old ~= nil and pkg.new ~= nil then
				value = pkg.old .. " → " .. pkg.new
			end
			table.insert(packageRows, ui.row({ gap = 8, align = "center" }, {
				ui.label({ text = pkg.name or "?", flexGrow = 1, color = "on_surface" }),
				ui.label({ text = value, color = "on_surface_variant" }),
			}))
		end
	else
		table.insert(packageRows, ui.label({ text = noctalia.tr("panel.aur_none"), color = "on_surface_variant" }))
	end

	panel.render(ui.column({ flexGrow = 1, gap = 16 }, {
		ui.row({ align = "center", justify = "space_between", gap = 8 }, header),
		ui.scroll({ flexGrow = 1, gap = 16 }, {
			ui.column({ gap = 6 }, {
				ui.label({ text = noctalia.tr("panel.aur_source"), fontWeight = "medium", color = "on_surface" }),
				ui.label({ text = statusLabel(), fontWeight = "medium", color = "on_surface" }),
				ui.label({
					text = noctalia.tr("tooltip.aur_count") .. ": " .. tostring(count),
					color = "on_surface_variant",
				}),
			}),
			ui.column({ gap = 8 }, {
				ui.label({ text = noctalia.tr("panel.interval"), color = "on_surface_variant" }),
				ui.select({
					options = intervalLabels(),
					selectedIndex = intervalIndex(hours),
					onChange = "onInterval",
				}),
			}),
			ui.row({ gap = 8 }, {
				ui.button({ text = noctalia.tr("panel.check_now"), variant = "primary", onClick = "onCheckNow" }),
				ui.button({ text = noctalia.tr("panel.open_yay"), onClick = "onOpenTerminal" }),
			}),
			ui.button({ text = noctalia.tr("panel.open_settings"), variant = "ghost", onClick = "onOpenSettings" }),
			ui.column({ gap = 8 }, {
				ui.label({ text = noctalia.tr("panel.aur_packages"), fontWeight = "medium", color = "on_surface" }),
				ui.column({ gap = 4 }, packageRows),
			}),
			ui.label({ text = noctalia.tr("panel.aur_note"), color = "on_surface_variant" }),
		}),
	}))
end

noctalia.state.watch(STATE_KEY, function(value)
	if type(value) == "table" then
		snapshot = value
		render()
	end
end)

function onOpen(_context)
	closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
	snapshot = noctalia.state.get(STATE_KEY)
	render()
end

function onInterval(index, _text)
	local i = (tonumber(index) or 0) + 1
	local hours = INTERVALS[i] or schedule.DEFAULT_HOURS
	request("set_interval", { hours = hours })
end

function onCheckNow()
	request("check")
end

function onOpenTerminal()
	openTerminal()
end

function onOpenSettings()
	noctalia.openSettings()
end

function onCloseClicked()
	panel.close()
end
