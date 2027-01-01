--!nonstrict

local parse = assert(dofile("../pacman-updates/lib/parse.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

local fixture = [[linux 6.12.8.arch1-1 -> 6.12.9.arch1-1
pacman 7.0.0-1 -> 7.0.0-2
noctalia 5.8.0-1 -> 5.8.1-1
]]

local packages = parse.parse(fixture)
assertEq(#packages, 3, "parse count")
assertEq(packages[1].name, "linux", "first package name")
assertEq(packages[1].old, "6.12.8.arch1-1", "first old version")
assertEq(packages[2].new, "7.0.0-2", "second new version")

local empty = parse.interpret(2, "", "", false, false)
assertEq(empty.ok, true, "exit 2 is success")
assertEq(empty.count, 0, "exit 2 count")

local updates = parse.interpret(0, fixture, "", false, false)
assertEq(updates.ok, true, "exit 0 is success")
assertEq(updates.count, 3, "exit 0 count")

local err = parse.interpret(1, "", "could not sync", false, false)
assertEq(err.ok, false, "exit 1 is error")
assertEq(err.error, "could not sync", "exit 1 stderr")

local timeout = parse.interpret(0, fixture, "", true, false)
assertEq(timeout.ok, false, "timeout is error")

if failed > 0 then
	error(tostring(failed) .. " parse tests failed")
end
print("parse tests passed")
