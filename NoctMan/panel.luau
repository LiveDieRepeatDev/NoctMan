--!nonstrict
-- Combined status panel: pacman and AUR lists with checkboxes, Select all,
-- a launch choice for pacman / yay / both, interval, check now, and self-update.
-- Does not write host config; interval changes go to the service.

local quote = require("./lib/quote.luau")
local schedule = require("./lib/schedule.luau")
local selectLib = require("./lib/select.luau")
local launch = require("./lib/launch.luau")

local STATE_KEY = "pacman_updates"
local AUR_STATE_KEY = "aur_updates"
local REQUEST_KEY = "pacman_request"
local UPDATE_STATE_KEY = "noctman_self_update"

local INTERVALS = { 1, 2, 3, 4, 6, 8, 12 }
local snapshot = noctalia.state.get(STATE_KEY)
local aurSnapshot = noctalia.state.get(AUR_STATE_KEY)
local updateSnapshot = noctalia.state.get(UPDATE_STATE_KEY)
local closeButton = true
local selectedMap = {}
local launchError = nil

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

local function statusLabel(current, updatesKey, uptodateKey)
	if current == nil then
		return noctalia.tr("status.idle")
	end
	if current.phase == "checking" then
		return noctalia.tr("status.checking")
	elseif current.phase == "offline" then
		return noctalia.tr("status.offline")
	elseif current.phase == "error" then
		return current.error or noctalia.tr("status.error")
	elseif current.phase == "ready" then
		if (current.count or 0) > 0 then
			return noctalia.trp(updatesKey, current.count)
		end
		return noctalia.tr(uptodateKey)
	end
	return noctalia.tr("status.idle")
end

local function packagesOf(current)
	if current ~= nil and type(current.packages) == "table" then
		return current.packages
	end
	return {}
end

local function pruneSelection()
	selectedMap = selectLib.prune(selectedMap, packagesOf(snapshot), packagesOf(aurSnapshot))
end

local function combinedPackages()
	local all = {}
	for _, pkg in ipairs(packagesOf(snapshot)) do
		table.insert(all, pkg)
	end
	for _, pkg in ipairs(packagesOf(aurSnapshot)) do
		table.insert(all, pkg)
	end
	return all
end

local function launchSelected(kind)
	pruneSelection()
	local pacmanNames = selectLib.selectedNames(packagesOf(snapshot), selectedMap)
	local aurNames = selectLib.selectedNames(packagesOf(aurSnapshot), selectedMap)
	local plan = launch.plan(kind, pacmanNames, aurNames)
	if not plan.ok then
		if plan.error == "nothing_selected" then
			launchError = noctalia.tr("panel.nothing_selected")
		else
			launchError = noctalia.tr("panel.choose_target")
		end
		noctalia.notifyError(noctalia.tr("title"), launchError)
		render()
		return
	end
	launchError = nil
	local dir = noctalia.pluginDir()
	if dir == nil then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
		return
	end
	local cmd = "sh " .. quote.sh(dir .. "/" .. plan.script)
	if plan.script == "open-both.sh" then
		cmd = cmd .. " " .. tostring(#plan.pacmanNames)
		local pacmanArgs = launch.shellArgs(plan.pacmanNames, quote.sh)
		local aurArgs = launch.shellArgs(plan.aurNames, quote.sh)
		if pacmanArgs ~= "" then
			cmd = cmd .. " " .. pacmanArgs
		end
		if aurArgs ~= "" then
			cmd = cmd .. " " .. aurArgs
		end
	elseif plan.script == "open-pacman.sh" then
		local args = launch.shellArgs(plan.pacmanNames, quote.sh)
		if args ~= "" then
			cmd = cmd .. " " .. args
		end
	else
		local args = launch.shellArgs(plan.aurNames, quote.sh)
		if args ~= "" then
			cmd = cmd .. " " .. args
		end
	end
	local launched = noctalia.runInTerminal(cmd)
	if not launched then
		noctalia.notifyError(noctalia.tr("title"), noctalia.tr("notify.terminal_failed"))
	end
end

local function packageRows(packages, emptyKey, prefix)
	local rows = {}
	if type(packages) ~= "table" or #packages == 0 then
		table.insert(rows, ui.label({ text = noctalia.tr(emptyKey), color = "on_surface_variant" }))
		return rows
	end
	for _, pkg in ipairs(packages) do
		local name = pkg.name or "?"
		local value = pkg.line or name
		if pkg.old ~= nil and pkg.new ~= nil then
			value = pkg.old .. " → " .. pkg.new
		end
		local checked = selectedMap[name] ~= false
		table.insert(rows, ui.row({ key = prefix .. name, gap = 8, align = "center" }, {
			ui.toggle({
				key = prefix .. "toggle:" .. name,
				checked = checked,
				onChange = function(isChecked)
					selectedMap[name] = isChecked == "true" or isChecked == true
					if selectedMap[name] then
						selectedMap[name] = nil
					else
						selectedMap[name] = false
					end
					render()
				end,
			}),
			ui.label({ text = name, flexGrow = 1, color = "on_surface" }),
			ui.label({ text = value, color = "on_surface_variant" }),
		}))
	end
	return rows
end

function render()
	pruneSelection()
	local hours = snapshot ~= nil and snapshot.intervalHours or schedule.DEFAULT_HOURS
	local header = {
		ui.label({ text = noctalia.tr("panel.title"), fontSize = 16, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
	}
	if closeButton then
		table.insert(header, ui.button({ glyph = "close", onClick = "onCloseClicked" }))
	end

	local allPackages = combinedPackages()
	local allOn = selectLib.allSelected(allPackages, selectedMap)
	local selfUpdateLabel = noctalia.tr("panel.self_update_idle")
	if type(updateSnapshot) == "table" then
		if updateSnapshot.phase == "checking" then
			selfUpdateLabel = noctalia.tr("panel.self_update_checking")
		elseif updateSnapshot.phase == "updating" then
			selfUpdateLabel = noctalia.tr("panel.self_update_updating")
		elseif updateSnapshot.phase == "updated" then
			selfUpdateLabel = noctalia.tr("panel.self_update_updated")
		elseif updateSnapshot.phase == "error" then
			selfUpdateLabel = updateSnapshot.error or noctalia.tr("status.error")
		elseif updateSnapshot.available == true then
			selfUpdateLabel = noctalia.tr("panel.self_update_available")
		elseif updateSnapshot.phase == "ready" then
			selfUpdateLabel = noctalia.tr("panel.self_update_current")
		end
	end

	local body = {
		ui.row({ align = "center", justify = "space_between", gap = 8 }, header),
		ui.scroll({ flexGrow = 1, gap = 16 }, {
			ui.column({ gap = 6 }, {
				ui.label({ text = noctalia.tr("panel.pacman_source"), fontWeight = "medium", color = "on_surface" }),
				ui.label({ text = statusLabel(snapshot, "status.updates", "status.uptodate"), color = "on_surface" }),
				ui.label({
					text = noctalia.tr("tooltip.count") .. ": " .. tostring(snapshot ~= nil and (snapshot.count or 0) or 0),
					color = "on_surface_variant",
				}),
				ui.label({ text = noctalia.tr("panel.aur_source"), fontWeight = "medium", color = "on_surface" }),
				ui.label({ text = statusLabel(aurSnapshot, "status.aur_updates", "status.aur_uptodate"), color = "on_surface" }),
				ui.label({
					text = noctalia.tr("tooltip.aur_count") .. ": " .. tostring(aurSnapshot ~= nil and (aurSnapshot.count or 0) or 0),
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
				ui.button({ text = noctalia.tr("panel.open_settings"), variant = "ghost", onClick = "onOpenSettings" }),
			}),
			ui.column({ gap = 8 }, {
				ui.row({ gap = 8, align = "center" }, {
					ui.toggle({
						checked = allOn,
						onChange = "onSelectAll",
					}),
					ui.label({ text = noctalia.tr("panel.select_all"), color = "on_surface", flexGrow = 1 }),
				}),
				ui.label({ text = noctalia.tr("panel.packages"), fontWeight = "medium", color = "on_surface" }),
				ui.column({ gap = 4 }, packageRows(packagesOf(snapshot), "panel.none", "pacman:")),
				ui.label({ text = noctalia.tr("panel.aur_packages"), fontWeight = "medium", color = "on_surface" }),
				ui.column({ gap = 4 }, packageRows(packagesOf(aurSnapshot), "panel.aur_none", "aur:")),
			}),
			ui.column({ gap = 8 }, {
				ui.label({ text = noctalia.tr("panel.launch"), fontWeight = "medium", color = "on_surface" }),
				ui.label({ text = noctalia.tr("panel.launch_hint"), color = "on_surface_variant" }),
				ui.row({ gap = 8 }, {
					ui.button({ text = noctalia.tr("panel.open_terminal"), onClick = "onLaunchPacman" }),
					ui.button({ text = noctalia.tr("panel.open_yay"), onClick = "onLaunchYay" }),
					ui.button({ text = noctalia.tr("panel.open_both"), variant = "primary", onClick = "onLaunchBoth" }),
				}),
			}),
			launchError ~= nil and ui.label({ text = launchError, color = "error" }) or ui.label({ text = "", color = "on_surface_variant" }),
			ui.column({ gap = 8 }, {
				ui.label({ text = noctalia.tr("panel.self_update"), fontWeight = "medium", color = "on_surface" }),
				ui.label({ text = selfUpdateLabel, color = "on_surface_variant" }),
				ui.row({ gap = 8 }, {
					ui.button({ text = noctalia.tr("panel.self_update_check"), onClick = "onCheckSelfUpdate" }),
					ui.button({
						text = noctalia.tr("panel.self_update_apply"),
						variant = "primary",
						enabled = type(updateSnapshot) == "table" and updateSnapshot.available == true,
						onClick = "onApplySelfUpdate",
					}),
				}),
			}),
			ui.label({ text = noctalia.tr("panel.note"), color = "on_surface_variant" }),
		}),
	}

	panel.render(ui.column({ flexGrow = 1, gap = 16 }, body))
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

function onOpen(_context)
	closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
	snapshot = noctalia.state.get(STATE_KEY)
	aurSnapshot = noctalia.state.get(AUR_STATE_KEY)
	updateSnapshot = noctalia.state.get(UPDATE_STATE_KEY)
	launchError = nil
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

function onSelectAll(value)
	local on = value == "true" or value == true
	selectedMap = selectLib.setAll(combinedPackages(), selectedMap, on)
	render()
end

function onLaunchPacman()
	launchSelected("pacman")
end

function onLaunchYay()
	launchSelected("yay")
end

function onLaunchBoth()
	launchSelected("both")
end

function onCheckSelfUpdate()
	request("check_self_update")
end

function onApplySelfUpdate()
	request("apply_self_update")
end

function onOpenSettings()
	noctalia.openSettings()
end

function onCloseClicked()
	panel.close()
end
