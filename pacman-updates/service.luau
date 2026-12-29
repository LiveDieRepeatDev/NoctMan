--!nonstrict
-- Headless checker: connectivity watch, twice-daily (or more frequent) checks,
-- and checkupdates. Publishes snapshot state for the bar widget and panel.
-- Never runs pacman -Sy as root and never installs or upgrades packages.

local parse = require("./lib/parse.luau")
local route = require("./lib/route.luau")
local schedule = require("./lib/schedule.luau")

local STATE_KEY = "pacman_updates"
local REQUEST_KEY = "pacman_request"
local DATA_FILE = "runtime.json"
local PROBE_URL = "https://archlinux.org"
local TICK_MS = 15000
local CHECK_TIMEOUT_MS = 60000

local snapshot = {
	phase = "idle",
	count = 0,
	packages = {},
	error = nil,
	online = false,
	checkedAtMs = nil,
	intervalHours = schedule.DEFAULT_HOURS,
}

local lastSuccessMs = nil
local lastOnline = false
local checking = false
local probing = false
local deferred = false
local forceNext = false
local lastRequestNonce = 0
local lastPublishedCount = 0

local function dataPath()
	local dir = noctalia.pluginDataDir()
	if dir == nil then
		return nil
	end
	return dir .. "/" .. DATA_FILE
end

local function persist()
	local path = dataPath()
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

local function publish()
	noctalia.state.set(STATE_KEY, snapshot)
	persist()
end

local function setPhase(phase, err)
	snapshot.phase = phase
	snapshot.error = err
	publish()
end

local function loadPersisted()
	local path = dataPath()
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
		snapshot.intervalHours = schedule.clampHours(decoded.intervalHours)
	end
	if type(decoded.packages) == "table" then
		snapshot.packages = decoded.packages
		snapshot.count = tonumber(decoded.count) or #decoded.packages
		lastPublishedCount = snapshot.count
	end
	if decoded.checkedAtMs ~= nil then
		snapshot.checkedAtMs = decoded.checkedAtMs
		lastSuccessMs = decoded.checkedAtMs
	end
	if decoded.phase == "ready" or decoded.phase == "error" then
		snapshot.phase = decoded.phase
		snapshot.error = decoded.error
	end
end

local function configuredInterval()
	return schedule.clampHours(noctalia.getConfig("check_interval_hours"))
end

local function applyInterval(hours)
	snapshot.intervalHours = schedule.clampHours(hours)
	publish()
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
		-- A failed check while the probe still thinks we are online is an error.
		-- If we lost connectivity, defer and retry when it returns.
		if snapshot.online then
			setPhase("error", result.error)
		else
			deferred = true
			setPhase("offline", nil)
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

local function setOnline(online)
	local becameOnline = online and not lastOnline
	lastOnline = online
	snapshot.online = online
	if not online then
		deferred = true
		if not checking then
			setPhase("offline", nil)
		end
		return
	end
	considerCheck(becameOnline)
end

local function probeConnectivity()
	if probing or checking then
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
		-- Transport success means the internet is reachable, regardless of HTTP status.
		setOnline(res ~= nil and res.ok == true)
	end)
	if not launched then
		probing = false
		-- If HTTP cannot start, fall back to the default-route hint.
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
		considerCheck(false)
	end
end

loadPersisted()
snapshot.intervalHours = configuredInterval()
-- A persisted panel override wins until the plugin setting changes.
do
	local path = dataPath()
	if path ~= nil then
		local raw = noctalia.readFile(path)
		if raw ~= nil and raw ~= "" then
			local decoded = noctalia.json.decode(raw)
			if type(decoded) == "table" and decoded.intervalHours ~= nil then
				snapshot.intervalHours = schedule.clampHours(decoded.intervalHours)
			end
		end
	end
end

noctalia.state.watch(REQUEST_KEY, handleRequest)
noctalia.setUpdateInterval(TICK_MS)
publish()
probeConnectivity()

function update()
	probeConnectivity()
	if snapshot.online then
		considerCheck(false)
	end
end

function onConfigChanged()
	applyInterval(configuredInterval())
	considerCheck(false)
end

function onResume()
	-- Network may still be coming up after wake; probe and retry.
	deferred = true
	lastOnline = false
	probeConnectivity()
end

function onIpc(event, payload)
	if event == "check" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	elseif event == "set_interval" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "set_interval", hours = payload })
	end
end
