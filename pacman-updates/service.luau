--!nonstrict
-- Headless checker: connectivity watch, twice-daily (or more frequent) checks,
-- checkupdates for the pacman icon, and yay -Qu minus pacman packages for the
-- AUR icon. Rechecks both icons after pacman or yay finishes an update.
-- Never runs pacman -Sy as root and never installs or upgrades packages.

local parse = require("./lib/parse.luau")
local aur = require("./lib/aur.luau")
local route = require("./lib/route.luau")
local schedule = require("./lib/schedule.luau")
local activity = require("./lib/activity.luau")

local STATE_KEY = "pacman_updates"
local REQUEST_KEY = "pacman_request"
local AUR_STATE_KEY = "aur_updates"
local AUR_REQUEST_KEY = "aur_request"
local DATA_FILE = "runtime.json"
local AUR_DATA_FILE = "runtime-aur.json"
local PROBE_URL = "https://archlinux.org"
local TICK_MS = 15000
local CHECK_TIMEOUT_MS = 60000
local AUR_TIMEOUT_MS = 90000

local snapshot = {
	phase = "idle",
	count = 0,
	packages = {},
	error = nil,
	online = false,
	checkedAtMs = nil,
	intervalHours = schedule.DEFAULT_HOURS,
}

local aurSnapshot = {
	phase = "idle",
	count = 0,
	packages = {},
	error = nil,
	online = false,
	checkedAtMs = nil,
	intervalHours = schedule.DEFAULT_HOURS,
}

local lastSuccessMs = nil
local aurLastSuccessMs = nil
local lastOnline = false
local checking = false
local aurChecking = false
local probing = false
local deferred = false
local aurDeferred = false
local forceNext = false
local aurForceNext = false
local lastRequestNonce = 0
local lastAurRequestNonce = 0
local lastPublishedCount = 0
local lastAurPublishedCount = 0
local activityState = nil
local pendingUpdateRecheck = false

local function dataPath(fileName)
	local dir = noctalia.pluginDataDir()
	if dir == nil then
		return nil
	end
	return dir .. "/" .. fileName
end

local function persist()
	local path = dataPath(DATA_FILE)
	if path == nil then
		return
	end
	local encoded = noctalia.json.encode({
		intervalHours = snapshot.intervalHours,
		count = snapshot.count,
		packages = snapshot.packages,
		checkedAtMs = snapshot.checkedAtMs,
		phase = snapshot.phase,
		error = snapshot.error,
	})
	if encoded ~= nil then
		noctalia.writeFile(path, encoded)
	end
end

local function persistAur()
	local path = dataPath(AUR_DATA_FILE)
	if path == nil then
		return
	end
	local encoded = noctalia.json.encode({
		intervalHours = aurSnapshot.intervalHours,
		count = aurSnapshot.count,
		packages = aurSnapshot.packages,
		checkedAtMs = aurSnapshot.checkedAtMs,
		phase = aurSnapshot.phase,
		error = aurSnapshot.error,
	})
	if encoded ~= nil then
		noctalia.writeFile(path, encoded)
	end
end

local function publish()
	noctalia.state.set(STATE_KEY, snapshot)
	persist()
end

local function publishAur()
	noctalia.state.set(AUR_STATE_KEY, aurSnapshot)
	persistAur()
end

local function setPhase(phase, err)
	snapshot.phase = phase
	snapshot.error = err
	publish()
end

local function setAurPhase(phase, err)
	aurSnapshot.phase = phase
	aurSnapshot.error = err
	publishAur()
end

local function loadPersistedFile(fileName, target, setLastSuccess, setLastCount)
	local path = dataPath(fileName)
	if path == nil then
		return
	end
	local raw = noctalia.readFile(path)
	if raw == nil or raw == "" then
		return
	end
	local decoded = noctalia.json.decode(raw)
	if type(decoded) ~= "table" then
		return
	end
	if decoded.intervalHours ~= nil then
		target.intervalHours = schedule.clampHours(decoded.intervalHours)
	end
	if type(decoded.packages) == "table" then
		target.packages = decoded.packages
		target.count = tonumber(decoded.count) or #decoded.packages
		setLastCount(target.count)
	end
	if decoded.checkedAtMs ~= nil then
		target.checkedAtMs = decoded.checkedAtMs
		setLastSuccess(decoded.checkedAtMs)
	end
	if decoded.phase == "ready" or decoded.phase == "error" then
		target.phase = decoded.phase
		target.error = decoded.error
	end
end

local function configuredInterval()
	return schedule.clampHours(noctalia.getConfig("check_interval_hours"))
end

local function applyInterval(hours)
	local clamped = schedule.clampHours(hours)
	snapshot.intervalHours = clamped
	aurSnapshot.intervalHours = clamped
	publish()
	publishAur()
end

local function shellOffline()
	local offline = noctalia.getSetting("shell.offline_mode")
	return offline == true
end

local function localRouteOnline()
	local text = noctalia.readFile("/proc/net/route")
	return route.hasDefaultRoute(text)
end

local function maybeNotify(newCount)
	if noctalia.getConfig("notify_on_updates") ~= true then
		lastPublishedCount = newCount
		return
	end
	if newCount > lastPublishedCount then
		noctalia.notify(noctalia.tr("notify.updates.title"), noctalia.trp("status.updates", newCount))
	end
	lastPublishedCount = newCount
end

local function maybeNotifyAur(newCount)
	if noctalia.getConfig("notify_on_updates") ~= true then
		lastAurPublishedCount = newCount
		return
	end
	if newCount > lastAurPublishedCount then
		noctalia.notify(noctalia.tr("notify.updates.title"), noctalia.trp("status.aur_updates", newCount))
	end
	lastAurPublishedCount = newCount
end

local function finishCheck(result)
	checking = false
	if result.ok then
		snapshot.packages = result.packages
		snapshot.count = result.count
		snapshot.checkedAtMs = noctalia.nowMs()
		lastSuccessMs = snapshot.checkedAtMs
		deferred = false
		snapshot.online = true
		setPhase("ready", nil)
		maybeNotify(result.count)
	else
		if snapshot.online then
			setPhase("error", result.error)
		else
			deferred = true
			setPhase("offline", nil)
		end
	end
end

local function finishAurCheck(result)
	aurChecking = false
	if result.ok then
		aurSnapshot.packages = result.packages
		aurSnapshot.count = result.count
		aurSnapshot.checkedAtMs = noctalia.nowMs()
		aurLastSuccessMs = aurSnapshot.checkedAtMs
		aurDeferred = false
		aurSnapshot.online = true
		setAurPhase("ready", nil)
		maybeNotifyAur(result.count)
	else
		if aurSnapshot.online then
			setAurPhase("error", result.error)
		else
			aurDeferred = true
			setAurPhase("offline", nil)
		end
	end
end

local function runCheck()
	if checking then
		return
	end
	if not noctalia.commandExists("checkupdates") then
		checking = false
		setPhase("error", "checkupdates not found; install pacman-contrib")
		return
	end
	checking = true
	setPhase("checking", nil)
	local launched = noctalia.runAsync({ "checkupdates" }, function(result)
		finishCheck(parse.interpret(result.exitCode, result.stdout, result.stderr, result.timedOut, result.stdoutTruncated))
	end, CHECK_TIMEOUT_MS)
	if not launched then
		checking = false
		setPhase("error", "could not start checkupdates")
	end
end

local function runAurCheck()
	if aurChecking then
		return
	end
	if not noctalia.commandExists("yay") then
		aurChecking = false
		setAurPhase("error", "yay not found; install yay")
		return
	end
	if not noctalia.commandExists("checkupdates") then
		aurChecking = false
		setAurPhase("error", "checkupdates not found; install pacman-contrib")
		return
	end
	aurChecking = true
	setAurPhase("checking", nil)
	local launchedPacman = noctalia.runAsync({ "checkupdates" }, function(pacmanRaw)
		local pacmanResult = parse.interpret(
			pacmanRaw.exitCode,
			pacmanRaw.stdout,
			pacmanRaw.stderr,
			pacmanRaw.timedOut,
			pacmanRaw.stdoutTruncated
		)
		local launchedYay = noctalia.runAsync({ "yay", "-Qu", "--color", "never" }, function(yayRaw)
			local yayResult = aur.interpret(
				yayRaw.exitCode,
				yayRaw.stdout,
				yayRaw.stderr,
				yayRaw.timedOut,
				yayRaw.stdoutTruncated
			)
			finishAurCheck(aur.filterResult(yayResult, pacmanResult))
		end, AUR_TIMEOUT_MS)
		if not launchedYay then
			aurChecking = false
			setAurPhase("error", "could not start yay")
		end
	end, CHECK_TIMEOUT_MS)
	if not launchedPacman then
		aurChecking = false
		setAurPhase("error", "could not start checkupdates")
	end
end

local function considerCheck(becameOnline)
	local should, reason = schedule.shouldCheck({
		online = snapshot.online,
		checking = checking,
		force = forceNext,
		becameOnline = becameOnline or deferred,
		lastSuccessMs = lastSuccessMs,
		nowMs = noctalia.nowMs(),
		intervalMs = schedule.intervalMs(snapshot.intervalHours),
	})
	if not snapshot.online then
		deferred = true
		if snapshot.phase ~= "checking" then
			setPhase("offline", nil)
		end
		return
	end
	if should then
		forceNext = false
		noctalia.log("pacman-updates check: " .. reason)
		runCheck()
	end
end

local function considerAurCheck(becameOnline)
	local should, reason = schedule.shouldCheck({
		online = aurSnapshot.online,
		checking = aurChecking,
		force = aurForceNext,
		becameOnline = becameOnline or aurDeferred,
		lastSuccessMs = aurLastSuccessMs,
		nowMs = noctalia.nowMs(),
		intervalMs = schedule.intervalMs(aurSnapshot.intervalHours),
	})
	if not aurSnapshot.online then
		aurDeferred = true
		if aurSnapshot.phase ~= "checking" then
			setAurPhase("offline", nil)
		end
		return
	end
	if should then
		aurForceNext = false
		noctalia.log("aur-updates check: " .. reason)
		runAurCheck()
	end
end

local function considerBoth(becameOnline)
	considerCheck(becameOnline)
	considerAurCheck(becameOnline)
end

local function recheckAfterUpdate()
	forceNext = true
	aurForceNext = true
	pendingUpdateRecheck = false
	noctalia.log("pacman or yay finished an update; rechecking both icons")
	if snapshot.online or aurSnapshot.online then
		considerBoth(false)
	else
		deferred = true
		aurDeferred = true
		probeConnectivity()
	end
end

local function watchPackageActivity()
	local lockText = noctalia.readFile(activity.LOCK_PATH)
	local logText = noctalia.readFile(activity.LOG_PATH)
	local finished, nextState = activity.observe(activityState, {
		lockHeld = activity.lockHeld(lockText),
		logText = logText,
	})
	activityState = nextState
	if finished then
		if checking or aurChecking then
			pendingUpdateRecheck = true
		else
			recheckAfterUpdate()
		end
	elseif pendingUpdateRecheck and not checking and not aurChecking then
		recheckAfterUpdate()
	end
end

local function setOnline(online)
	local becameOnline = online and not lastOnline
	lastOnline = online
	snapshot.online = online
	aurSnapshot.online = online
	if not online then
		deferred = true
		aurDeferred = true
		if not checking then
			setPhase("offline", nil)
		end
		if not aurChecking then
			setAurPhase("offline", nil)
		end
		return
	end
	considerBoth(becameOnline)
end

function probeConnectivity()
	if probing then
		return
	end
	if shellOffline() then
		setOnline(false)
		return
	end
	if not localRouteOnline() then
		setOnline(false)
		return
	end
	probing = true
	local launched = noctalia.http({ url = PROBE_URL, method = "GET", follow_redirects = true }, function(res)
		probing = false
		setOnline(res ~= nil and res.ok == true)
	end)
	if not launched then
		probing = false
		setOnline(localRouteOnline() and not shellOffline())
	end
end

local function handleRequest(value)
	if type(value) ~= "table" then
		return
	end
	local nonce = tonumber(value.nonce) or 0
	if nonce <= lastRequestNonce then
		return
	end
	lastRequestNonce = nonce
	if value.action == "check" then
		forceNext = true
		if snapshot.online then
			considerCheck(false)
		else
			deferred = true
			probeConnectivity()
		end
	elseif value.action == "set_interval" then
		applyInterval(value.hours)
		considerBoth(false)
	end
end

local function handleAurRequest(value)
	if type(value) ~= "table" then
		return
	end
	local nonce = tonumber(value.nonce) or 0
	if nonce <= lastAurRequestNonce then
		return
	end
	lastAurRequestNonce = nonce
	if value.action == "check" then
		aurForceNext = true
		if aurSnapshot.online then
			considerAurCheck(false)
		else
			aurDeferred = true
			probeConnectivity()
		end
	elseif value.action == "set_interval" then
		applyInterval(value.hours)
		considerBoth(false)
	end
end

loadPersistedFile(DATA_FILE, snapshot, function(ms)
	lastSuccessMs = ms
end, function(count)
	lastPublishedCount = count
end)
loadPersistedFile(AUR_DATA_FILE, aurSnapshot, function(ms)
	aurLastSuccessMs = ms
end, function(count)
	lastAurPublishedCount = count
end)

snapshot.intervalHours = configuredInterval()
aurSnapshot.intervalHours = snapshot.intervalHours
do
	local path = dataPath(DATA_FILE)
	if path ~= nil then
		local raw = noctalia.readFile(path)
		if raw ~= nil and raw ~= "" then
			local decoded = noctalia.json.decode(raw)
			if type(decoded) == "table" and decoded.intervalHours ~= nil then
				snapshot.intervalHours = schedule.clampHours(decoded.intervalHours)
				aurSnapshot.intervalHours = snapshot.intervalHours
			end
		end
	end
end

noctalia.state.watch(REQUEST_KEY, handleRequest)
noctalia.state.watch(AUR_REQUEST_KEY, handleAurRequest)
noctalia.setUpdateInterval(TICK_MS)
publish()
publishAur()
watchPackageActivity()
probeConnectivity()

function update()
	watchPackageActivity()
	probeConnectivity()
	if snapshot.online then
		considerCheck(false)
	end
	if aurSnapshot.online then
		considerAurCheck(false)
	end
end

function onConfigChanged()
	applyInterval(configuredInterval())
	considerBoth(false)
end

function onResume()
	deferred = true
	aurDeferred = true
	lastOnline = false
	probeConnectivity()
end

function onIpc(event, payload)
	if event == "check" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	elseif event == "check_aur" then
		handleAurRequest({ nonce = lastAurRequestNonce + 1, action = "check" })
	elseif event == "set_interval" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "set_interval", hours = payload })
	end
end
