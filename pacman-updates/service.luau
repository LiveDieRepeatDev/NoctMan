--!nonstrict
-- Headless checker: connectivity watch, twice-daily (or more frequent) checks,
-- checkupdates for pacman, then yay -Qu minus pacman packages for AUR.
-- Checks are sequential: the yay check starts only after the pacman check
-- finishes, including startup, the scheduled interval, and the recheck after
-- pacman or yay finishes an update.
-- Never runs pacman -Sy as root and never installs or upgrades packages.
-- Self-update checks GitHub on the same occasions as package checks and
-- installs a newer plugin copy automatically. It never uses sudo.

local parse = require("./lib/parse.luau")
local aur = require("./lib/aur.luau")
local route = require("./lib/route.luau")
local schedule = require("./lib/schedule.luau")
local activity = require("./lib/activity.luau")
local pipeline = require("./lib/pipeline.luau")
local selfupdate = require("./lib/selfupdate.luau")

local STATE_KEY = "pacman_updates"
local REQUEST_KEY = "pacman_request"
local AUR_STATE_KEY = "aur_updates"
local AUR_REQUEST_KEY = "aur_request"
local UPDATE_STATE_KEY = "noctman_self_update"
local DATA_FILE = "runtime.json"
local AUR_DATA_FILE = "runtime-aur.json"
local UPDATE_DATA_FILE = "self-update.json"
local COMMIT_FILE = "installed-commit"
local PROBE_URL = "https://archlinux.org"
local TICK_MS = 15000
local CHECK_TIMEOUT_MS = 60000
local AUR_TIMEOUT_MS = 60000
local SELF_UPDATE_INTERVAL_MS = 12 * 60 * 60 * 1000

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

local updateSnapshot = {
	phase = "idle",
	available = false,
	localVersion = nil,
	remoteVersion = nil,
	remoteRef = nil,
	remoteCommit = nil,
	remoteDescendant = false,
	readonlyNotifiedKey = nil,
	kind = nil,
	error = nil,
	checkedAtMs = nil,
}

local lastSuccessMs = nil
local aurRetry = false
local aurRetryAttempts = 0
local aurRetryAtMs = nil
local lastOnline = false
local probing = false
local deferred = false
local forceNext = false
local lastRequestNonce = 0
local lastAurRequestNonce = 0
local lastPublishedCount = 0
local lastAurPublishedCount = 0
local activityState = nil
local pendingUpdateRecheck = false
local checkPipeline = pipeline.new()
local lastPacmanResult = nil
local lastSelfUpdateCheckMs = nil
local selfUpdateChecking = false
local applyingUpdate = false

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

local function persistUpdate()
	local path = dataPath(UPDATE_DATA_FILE)
	if path == nil then
		return
	end
	local encoded = noctalia.json.encode(updateSnapshot)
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

local function publishUpdate()
	noctalia.state.set(UPDATE_STATE_KEY, updateSnapshot)
	persistUpdate()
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

local function setUpdatePhase(phase, err)
	updateSnapshot.phase = phase
	updateSnapshot.error = err
	publishUpdate()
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

local function localVersion()
	local dir = noctalia.pluginDir()
	if dir == nil then
		return nil
	end
	return selfupdate.parseVersion(noctalia.readFile(dir .. "/plugin.toml"))
end

local function installedCommit()
	local path = dataPath(COMMIT_FILE)
	if path ~= nil then
		local raw = noctalia.readFile(path)
		if raw ~= nil then
			local sha = string.match(raw, "([0-9a-f]+)")
			if sha ~= nil then
				return sha
			end
		end
	end
	local dir = noctalia.pluginDir()
	if dir ~= nil then
		local raw = noctalia.readFile(dir .. "/.noctman-commit")
		if raw ~= nil then
			return string.match(raw, "([0-9a-f]+)")
		end
	end
	return nil
end

local function recordCommit(sha)
	if type(sha) ~= "string" or sha == "" then
		return
	end
	local path = dataPath(COMMIT_FILE)
	if path ~= nil then
		noctalia.writeFile(path, sha .. "\n")
	end
end

local function finishCheck(result)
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
	if result.ok then
		aurSnapshot.packages = result.packages
		aurSnapshot.count = result.count
		aurSnapshot.checkedAtMs = noctalia.nowMs()
		deferred = false
		aurSnapshot.online = true
		setAurPhase("ready", nil)
		aurRetry = false
		aurRetryAttempts = 0
		aurRetryAtMs = nil
		maybeNotifyAur(result.count)
	else
		local retryable = pipeline.shouldRetryAur({
			pacmanOk = lastPacmanResult ~= nil and lastPacmanResult.ok == true,
			aurOk = false,
			aurFailed = true,
			aurError = result.error,
			attempts = aurRetryAttempts,
		})
		if retryable then
			aurRetryAttempts = aurRetryAttempts + 1
			aurRetryAtMs = noctalia.nowMs() + pipeline.aurRetryDelayMs(aurRetryAttempts)
			aurRetry = true
		else
			aurRetry = false
			aurRetryAtMs = nil
		end
		if aurSnapshot.online then
			setAurPhase("error", result.error)
		else
			deferred = true
			setAurPhase("offline", nil)
		end
	end
end

local function finishCycle()
	pipeline.yayFinished(checkPipeline)
	if pendingUpdateRecheck then
		pendingUpdateRecheck = false
		forceNext = true
	end
end

local runAurCheck

local function startAurCheck()
	local nextStep = pipeline.pacmanFinished(checkPipeline)
	if nextStep ~= "yay" then
		return
	end
	runAurCheck()
end

runAurCheck = function()
	if not noctalia.commandExists("yay") then
		finishAurCheck({ ok = false, error = "yay not found; install yay", packages = {}, count = 0 })
		finishCycle()
		return
	end
	if lastPacmanResult == nil or lastPacmanResult.ok ~= true then
		local err = "could not list pacman updates to exclude from the AUR list"
		if lastPacmanResult ~= nil and lastPacmanResult.error ~= nil then
			err = lastPacmanResult.error
		end
		finishAurCheck({ ok = false, error = err, packages = {}, count = 0 })
		finishCycle()
		return
	end
	setAurPhase("checking", nil)
	local launchedYay = noctalia.runAsync({ "yay", "-Qu", "--color", "never" }, function(yayRaw)
		local yayResult = aur.interpret(
			yayRaw.exitCode,
			yayRaw.stdout,
			yayRaw.stderr,
			yayRaw.timedOut,
			yayRaw.stdoutTruncated
		)
		finishAurCheck(aur.filterResult(yayResult, lastPacmanResult))
		finishCycle()
	end, AUR_TIMEOUT_MS)
	if not launchedYay then
		finishAurCheck({ ok = false, error = "could not start yay", packages = {}, count = 0 })
		finishCycle()
	end
end

local function runChecks()
	if pipeline.busy(checkPipeline) then
		return
	end
	if pipeline.start(checkPipeline) ~= "pacman" then
		return
	end
	if not noctalia.commandExists("checkupdates") then
		lastPacmanResult = { ok = false, error = "checkupdates not found; install pacman-contrib", packages = {}, count = 0 }
		finishCheck(lastPacmanResult)
		startAurCheck()
		return
	end
	setPhase("checking", nil)
	setAurPhase("checking", nil)
	local launched = noctalia.runAsync({ "checkupdates" }, function(result)
		lastPacmanResult = parse.interpret(result.exitCode, result.stdout, result.stderr, result.timedOut, result.stdoutTruncated)
		finishCheck(lastPacmanResult)
		-- Yay starts only after the pacman check callback has finished.
		startAurCheck()
	end, CHECK_TIMEOUT_MS)
	if not launched then
		lastPacmanResult = { ok = false, error = "could not start checkupdates", packages = {}, count = 0 }
		finishCheck(lastPacmanResult)
		startAurCheck()
	end
end

local checkSelfUpdate

local function considerChecks(becameOnline)
	local should, reason = schedule.shouldCheck({
		online = snapshot.online,
		checking = pipeline.busy(checkPipeline),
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
		if aurSnapshot.phase ~= "checking" then
			setAurPhase("offline", nil)
		end
		return
	end
	if should then
		forceNext = false
		aurRetry = false
		aurRetryAttempts = 0
		aurRetryAtMs = nil
		noctalia.log("noctman check: " .. reason .. " (pacman, then yay)")
		runChecks()
		-- Same occasions as the package check: look for a newer NoctMan and
		-- install it automatically when the copy install is writable.
		checkSelfUpdate(true)
	elseif pipeline.shouldRetryAur({
		busy = pipeline.busy(checkPipeline),
		pacmanOk = lastPacmanResult ~= nil and lastPacmanResult.ok == true,
		aurOk = aurSnapshot.phase == "ready",
		aurFailed = aurRetry,
		aurError = aurSnapshot.error,
		attempts = aurRetryAttempts - 1,
		nowMs = noctalia.nowMs(),
		nextRetryMs = aurRetryAtMs,
	}) then
		if pipeline.startAurRetry(checkPipeline) == "yay" then
			noctalia.log("noctman check: retrying yay after pacman succeeded")
			runAurCheck()
		end
	end
end

local applySelfUpdate

local function githubHeaders()
	return {
		"Accept: application/vnd.github+json",
		"User-Agent: NoctMan",
	}
end

local function finishRemote(remote)
	selfUpdateChecking = false
	lastSelfUpdateCheckMs = noctalia.nowMs()
	updateSnapshot.checkedAtMs = lastSelfUpdateCheckMs
	updateSnapshot.localVersion = localVersion()
	updateSnapshot.remoteVersion = remote.version
	updateSnapshot.remoteRef = remote.ref
	updateSnapshot.remoteCommit = remote.commit or remote.sha
	updateSnapshot.kind = remote.kind
	updateSnapshot.remoteDescendant = remote.descendant == true
	local installed = {
		version = updateSnapshot.localVersion,
		commit = installedCommit(),
	}
	if selfupdate.shouldAdoptRemoteCommit(installed.commit, remote.version, installed.version) then
		recordCommit(remote.commit)
		installed.commit = remote.commit
	end
	updateSnapshot.available = selfupdate.shouldInstall(installed, remote)
	setUpdatePhase("ready", nil)
	if updateSnapshot.available then
		applySelfUpdate()
	end
end

local function finishRemoteAfterAncestry(remote)
	local installedCommitSha = installedCommit()
	local remoteCommit = remote.commit or remote.sha
	local versionsMatch = selfupdate.compareVersion(remote.version, localVersion()) == 0
	if not versionsMatch or installedCommitSha == nil or remoteCommit == nil or installedCommitSha == remoteCommit then
		remote.descendant = false
		finishRemote(remote)
		return
	end
	local launched = noctalia.http({
		url = selfupdate.compareUrl(installedCommitSha, remoteCommit),
		method = "GET",
		follow_redirects = true,
		headers = githubHeaders(),
	}, function(res)
		if res == nil or res.ok ~= true then
			-- Ancestry cannot be proven, so do not install.
			remote.descendant = false
			finishRemote(remote)
			return
		end
		remote.descendant = selfupdate.isDescendant(selfupdate.parseCompare(res.body))
		finishRemote(remote)
	end)
	if not launched then
		remote.descendant = false
		finishRemote(remote)
	end
end

local function fetchRemoteToml(remote, commitSha)
	local launched = noctalia.http({
		url = selfupdate.tomlUrl(remote.ref),
		method = "GET",
		follow_redirects = true,
		headers = githubHeaders(),
	}, function(res)
		if res == nil or res.ok ~= true then
			selfUpdateChecking = false
			setUpdatePhase("error", "could not read remote plugin.toml")
			return
		end
		remote.version = selfupdate.parseVersion(res.body) or remote.version
		remote.commit = commitSha or remote.commit
		finishRemoteAfterAncestry(remote)
	end)
	if not launched then
		selfUpdateChecking = false
		setUpdatePhase("error", "could not start the NoctMan version request")
	end
end

local function fetchCommitAt(url, remote, failure)
	local launched = noctalia.http({
		url = url,
		method = "GET",
		follow_redirects = true,
		headers = githubHeaders(),
	}, function(res)
		if res == nil or res.ok ~= true then
			selfUpdateChecking = false
			setUpdatePhase("error", failure)
			return
		end
		local parsed = selfupdate.parseCommit(res.body)
		if parsed == nil then
			selfUpdateChecking = false
			setUpdatePhase("error", failure)
			return
		end
		local bound = nil
		if remote ~= nil and remote.kind == "release" then
			-- The archive and the recorded commit are the release tag's SHA,
			-- never the latest commit on main.
			bound = selfupdate.bindRelease(remote, parsed.sha, nil)
		else
			bound = selfupdate.bindCommit(parsed.sha)
		end
		if bound == nil then
			selfUpdateChecking = false
			setUpdatePhase("error", failure)
			return
		end
		fetchRemoteToml(bound, bound.commit)
	end)
	if not launched then
		selfUpdateChecking = false
		setUpdatePhase("error", failure)
	end
end

local function fetchMainCommit()
	fetchCommitAt(selfupdate.COMMIT_URL, nil, "could not read the latest NoctMan commit")
end

local function fetchReleaseCommit(release)
	fetchCommitAt(selfupdate.commitRefUrl(release.tag), release, "could not read the NoctMan release commit")
end

checkSelfUpdate = function(force)
	if selfUpdateChecking or applyingUpdate then
		return
	end
	if not snapshot.online then
		return
	end
	if not force and lastSelfUpdateCheckMs ~= nil then
		if (noctalia.nowMs() - lastSelfUpdateCheckMs) < SELF_UPDATE_INTERVAL_MS then
			return
		end
	end
	selfUpdateChecking = true
	setUpdatePhase("checking", nil)
	local launched = noctalia.http({
		url = selfupdate.RELEASES_URL,
		method = "GET",
		follow_redirects = true,
		headers = githubHeaders(),
	}, function(res)
		if res ~= nil and res.ok == true then
			local release = selfupdate.parseRelease(res.body)
			if release ~= nil then
				fetchReleaseCommit(release)
				return
			end
		end
		-- No published release: follow the latest commit on main.
		fetchMainCommit(nil)
	end)
	if not launched then
		selfUpdateChecking = false
		setUpdatePhase("error", "could not start the NoctMan release request")
	end
end

applySelfUpdate = function()
	if applyingUpdate then
		return
	end
	if updateSnapshot.available ~= true or updateSnapshot.remoteRef == nil then
		return
	end
	local installed = {
		version = localVersion(),
		commit = installedCommit(),
	}
	local remote = {
		version = updateSnapshot.remoteVersion,
		commit = updateSnapshot.remoteCommit,
		ref = updateSnapshot.remoteRef,
		descendant = updateSnapshot.remoteDescendant == true,
	}
	if not selfupdate.shouldInstall(installed, remote) then
		updateSnapshot.available = false
		setUpdatePhase("ready", nil)
		return
	end
	local pluginDir = noctalia.pluginDir()
	local dataDir = noctalia.pluginDataDir()
	if pluginDir == nil or dataDir == nil then
		setUpdatePhase("error", "could not find the installed plugin directory")
		return
	end
	local probe = pluginDir .. "/.noctman-write-test"
	local wrote = noctalia.writeFile(probe, "ok\n")
	if not wrote then
		local noticeKey = tostring(updateSnapshot.remoteVersion or "") .. "|" .. tostring(updateSnapshot.remoteCommit or updateSnapshot.remoteRef or "")
		setUpdatePhase("error", noctalia.tr("panel.self_update_readonly"))
		if updateSnapshot.readonlyNotifiedKey ~= noticeKey then
			updateSnapshot.readonlyNotifiedKey = noticeKey
			publishUpdate()
			noctalia.notify(noctalia.tr("title"), noctalia.tr("panel.self_update_readonly"))
		end
		return
	end
	noctalia.removeFile(probe)
	applyingUpdate = true
	setUpdatePhase("updating", nil)
	local script = pluginDir .. "/self-update.sh"
	local launched = noctalia.runAsync({
		"sh",
		script,
		pluginDir,
		dataDir,
		updateSnapshot.remoteRef,
	}, function(result)
		applyingUpdate = false
		if result.timedOut then
			setUpdatePhase("error", "NoctMan self-update timed out")
			return
		end
		if result.exitCode ~= 0 then
			local err = result.stderr
			if err == nil or err == "" then
				err = "NoctMan self-update failed"
			end
			setUpdatePhase("error", err)
			return
		end
		if updateSnapshot.remoteCommit ~= nil then
			recordCommit(updateSnapshot.remoteCommit)
		end
		updateSnapshot.available = false
		updateSnapshot.localVersion = localVersion()
		setUpdatePhase("updated", nil)
		noctalia.notify(noctalia.tr("title"), noctalia.tr("notify.self_update_done"))
	end, 60000)
	if not launched then
		applyingUpdate = false
		setUpdatePhase("error", "could not start the NoctMan self-update script")
	end
end

local function recheckAfterUpdate()
	forceNext = true
	pendingUpdateRecheck = false
	noctalia.log("pacman or yay finished an update; rechecking pacman, then yay")
	if snapshot.online then
		considerChecks(false)
	else
		deferred = true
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
		if pipeline.busy(checkPipeline) then
			pendingUpdateRecheck = true
		else
			recheckAfterUpdate()
		end
	elseif pendingUpdateRecheck and not pipeline.busy(checkPipeline) then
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
		if snapshot.phase ~= "checking" then
			setPhase("offline", nil)
		end
		if aurSnapshot.phase ~= "checking" then
			setAurPhase("offline", nil)
		end
		return
	end
	considerChecks(becameOnline)
	if becameOnline then
		checkSelfUpdate(true)
	end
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
			considerChecks(false)
		else
			deferred = true
			probeConnectivity()
		end
		checkSelfUpdate(true)
	elseif value.action == "set_interval" then
		applyInterval(value.hours)
		considerChecks(false)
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
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	elseif value.action == "set_interval" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "set_interval", hours = value.hours })
	end
end

loadPersistedFile(DATA_FILE, snapshot, function(ms)
	lastSuccessMs = ms
end, function(count)
	lastPublishedCount = count
end)
loadPersistedFile(AUR_DATA_FILE, aurSnapshot, function(_ms)
end, function(count)
	lastAurPublishedCount = count
end)

do
	local path = dataPath(UPDATE_DATA_FILE)
	if path ~= nil then
		local raw = noctalia.readFile(path)
		if raw ~= nil and raw ~= "" then
			local decoded = noctalia.json.decode(raw)
			if type(decoded) == "table" then
				updateSnapshot.available = decoded.available == true
				updateSnapshot.localVersion = decoded.localVersion
				updateSnapshot.remoteVersion = decoded.remoteVersion
				updateSnapshot.remoteRef = decoded.remoteRef
				updateSnapshot.remoteCommit = decoded.remoteCommit
				updateSnapshot.remoteDescendant = decoded.remoteDescendant == true
				updateSnapshot.readonlyNotifiedKey = decoded.readonlyNotifiedKey
				updateSnapshot.kind = decoded.kind
				updateSnapshot.checkedAtMs = decoded.checkedAtMs
				if decoded.phase == "ready" or decoded.phase == "error" or decoded.phase == "updated" then
					updateSnapshot.phase = decoded.phase
					updateSnapshot.error = decoded.error
				end
			end
		end
	end
end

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

updateSnapshot.localVersion = localVersion()

noctalia.state.watch(REQUEST_KEY, handleRequest)
noctalia.state.watch(AUR_REQUEST_KEY, handleAurRequest)
noctalia.setUpdateInterval(TICK_MS)
publish()
publishAur()
publishUpdate()
watchPackageActivity()
probeConnectivity()

function update()
	watchPackageActivity()
	probeConnectivity()
	if snapshot.online then
		considerChecks(false)
	end
end

function onConfigChanged()
	applyInterval(configuredInterval())
	considerChecks(false)
end

function onResume()
	deferred = true
	lastOnline = false
	probeConnectivity()
end

function onIpc(event, payload)
	if event == "check" or event == "check_aur" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "check" })
	elseif event == "set_interval" then
		handleRequest({ nonce = lastRequestNonce + 1, action = "set_interval", hours = payload })
	end
end
