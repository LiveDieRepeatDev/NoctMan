--!nonstrict

local route = assert(dofile("../pacman-updates/lib/route.luau"))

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

assertEq(route.hasDefaultRoute(read("fixtures/route-online.txt")), true, "online fixture")
assertEq(route.hasDefaultRoute(read("fixtures/route-offline.txt")), false, "offline fixture")
assertEq(route.hasDefaultRoute(""), false, "empty route table")
assertEq(route.hasDefaultRoute(nil), false, "nil route table")

if failed > 0 then
	error(tostring(failed) .. " route tests failed")
end
print("route tests passed")
