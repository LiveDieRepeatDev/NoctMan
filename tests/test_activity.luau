--!nonstrict

local activity = assert(dofile("../pacman-updates/lib/activity.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

local function read(path)
	local f = io.open(path, "r")
	if f == nil then
		error("missing fixture " .. path)
	end
	local text = f:read("*a")
	f:close()
	return text
end

assertEq(activity.lockHeld(nil), false, "missing lock is free")
assertEq(activity.lockHeld(""), true, "present lock is held")
assertEq(activity.lockHeld("1234"), true, "lock contents mean held")

local idleLog = read("fixtures/pacman-log-idle.txt")
local updateLog = read("fixtures/pacman-log-update.txt")

assertEq(activity.logShowsUpdate(idleLog), false, "sync-only log is not an update")
assertEq(activity.logShowsUpdate(updateLog), true, "upgrade log is an update")

local finished, state = activity.observe(nil, { lockHeld = false, logText = idleLog })
assertEq(finished, false, "first observation does not recheck")

finished, state = activity.observe(state, { lockHeld = true, logText = idleLog })
assertEq(finished, false, "lock appearing is not finished")

finished, state = activity.observe(state, { lockHeld = false, logText = idleLog })
assertEq(finished, true, "lock release means pacman or yay finished")

finished, state = activity.observe(state, { lockHeld = false, logText = idleLog })
assertEq(finished, false, "unchanged idle state does not recheck")

finished, state = activity.observe(state, { lockHeld = false, logText = idleLog .. updateLog })
assertEq(finished, true, "new upgrade lines mean an update finished")

if failed > 0 then
	error(tostring(failed) .. " activity tests failed")
end
print("activity tests passed")
