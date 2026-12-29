--!nonstrict

local schedule = assert(dofile("../pacman-updates/lib/schedule.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

assertEq(schedule.clampHours(nil), 12, "default hours")
assertEq(schedule.clampHours(0), 1, "min hours")
assertEq(schedule.clampHours(24), 12, "max hours keeps twice daily")
assertEq(schedule.intervalMs(12), 12 * 60 * 60 * 1000, "12h interval ms")

local hour = 60 * 60 * 1000
local base = {
	online = true,
	checking = false,
	force = false,
	becameOnline = false,
	lastSuccessMs = 0,
	nowMs = 11 * hour,
	intervalMs = schedule.intervalMs(12),
}

local should, reason = schedule.shouldCheck(base)
assertEq(should, false, "before interval")
assertEq(reason, "wait", "wait reason")

base.nowMs = 12 * hour
should, reason = schedule.shouldCheck(base)
assertEq(should, true, "at 12h interval")
assertEq(reason, "interval", "interval reason")

base.online = false
should, reason = schedule.shouldCheck(base)
assertEq(should, false, "offline skips")
assertEq(reason, "offline", "offline reason")

base.online = true
base.becameOnline = true
base.nowMs = 1 * hour
should, reason = schedule.shouldCheck(base)
assertEq(should, true, "check when connectivity returns")
assertEq(reason, "connectivity", "connectivity reason")

base.becameOnline = false
base.lastSuccessMs = nil
should, reason = schedule.shouldCheck(base)
assertEq(should, true, "first online check")
assertEq(reason, "startup", "startup reason")

base.checking = true
should, reason = schedule.shouldCheck(base)
assertEq(should, false, "busy skips")

if failed > 0 then
	error(tostring(failed) .. " schedule tests failed")
end
print("schedule tests passed")
