--!nonstrict

local parse = assert(dofile("../pacman-updates/lib/parse.luau"))
local aur = assert(dofile("../pacman-updates/lib/aur.luau"))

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

local function namesOf(packages)
	local names = {}
	for _, pkg in ipairs(packages) do
		table.insert(names, pkg.name)
	end
	return table.concat(names, ",")
end

local yayText = read("fixtures/yay-updates.txt")
local pacmanText = read("fixtures/pacman-updates.txt")
local yayPackages = aur.parse(yayText)
local pacmanPackages = parse.parse(pacmanText)

assertEq(#yayPackages, 5, "yay fixture lists repo and AUR packages")
assertEq(#pacmanPackages, 3, "pacman fixture count")

local filtered = aur.excludePacman(yayPackages, pacmanPackages)
assertEq(#filtered, 3, "AUR list drops pacman packages")
assertEq(namesOf(filtered), "yay,google-chrome,noctalia-git", "AUR-only and yay-installed names remain")

local pacmanNames = aur.names(pacmanPackages)
for _, pkg in ipairs(filtered) do
	assertEq(pacmanNames[pkg.name] == true, false, "kept package is absent from pacman list: " .. pkg.name)
end

local yayResult = aur.interpret(0, yayText, "", false, false)
local pacmanResult = parse.interpret(0, pacmanText, "", false, false)
local combined = aur.filterResult(yayResult, pacmanResult)
assertEq(combined.ok, true, "combined filter succeeds")
assertEq(combined.count, 3, "combined filter count")
assertEq(namesOf(combined.packages), "yay,google-chrome,noctalia-git", "combined filter names")

local emptyYay = aur.interpret(1, "", "", false, false)
assertEq(emptyYay.ok, true, "yay exit 1 with empty output is success")
assertEq(emptyYay.count, 0, "empty yay list count")

local failedYay = aur.filterResult(aur.interpret(1, "", "rpc error", false, false), pacmanResult)
assertEq(failedYay.ok, false, "yay failure stays an error")

local failedPacman = aur.filterResult(yayResult, parse.interpret(1, "", "could not sync", false, false))
assertEq(failedPacman.ok, false, "pacman failure blocks an unfiltered AUR list")

if failed > 0 then
	error(tostring(failed) .. " aur tests failed")
end
print("aur tests passed")
