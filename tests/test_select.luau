--!nonstrict

local parse = assert(dofile("../NoctMan/lib/parse.luau"))
local aur = assert(dofile("../NoctMan/lib/aur.luau"))
local selectLib = assert(dofile("../NoctMan/lib/select.luau"))
local launch = assert(dofile("../NoctMan/lib/launch.luau"))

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

local function joined(names)
	return table.concat(names, ",")
end

local pacmanPackages = parse.parse(read("fixtures/pacman-updates.txt"))
local yayPackages = aur.excludePacman(aur.parse(read("fixtures/yay-updates.txt")), pacmanPackages)

assertEq(joined(selectLib.selectedNames(pacmanPackages, {})), "linux,pacman,noctalia", "all pacman updates start selected")
assertEq(joined(selectLib.selectedNames(yayPackages, {})), "yay,google-chrome,noctalia-git", "all AUR updates start selected")
assertEq(selectLib.allSelected(pacmanPackages, {}), true, "select all is on by default")

local unchecked = { pacman = false, ["google-chrome"] = false }
assertEq(joined(selectLib.selectedNames(pacmanPackages, unchecked)), "linux,noctalia", "unchecked pacman package is excluded")
assertEq(joined(selectLib.selectedNames(yayPackages, unchecked)), "yay,noctalia-git", "unchecked AUR package is excluded")

local none = selectLib.setAll(pacmanPackages, {}, false)
assertEq(selectLib.noneSelected(pacmanPackages, none), true, "select all off clears the list")
assertEq(launch.plan("pacman", selectLib.selectedNames(pacmanPackages, none), {}).ok, false, "empty pacman selection does not launch")
assertEq(launch.plan("yay", {}, selectLib.selectedNames(yayPackages, selectLib.setAll(yayPackages, {}, false))).error, "nothing_selected", "empty yay selection does not launch")

local pacmanPlan = launch.plan("pacman", { "linux", "noctalia" }, { "yay" })
assertEq(pacmanPlan.ok, true, "pacman plan accepts selected names")
assertEq(joined(pacmanPlan.pacmanNames), "linux,noctalia", "pacman plan keeps only selected pacman names")
assertEq(#pacmanPlan.aurNames, 0, "pacman plan does not pass AUR names")

local yayPlan = launch.plan("yay", { "linux" }, { "yay", "noctalia-git" })
assertEq(joined(yayPlan.aurNames), "yay,noctalia-git", "yay plan keeps only selected AUR names")

local bothPlan = launch.plan("both", { "linux" }, { "yay" })
assertEq(bothPlan.script, "open-both.sh", "both uses the sequential script")
assertEq(joined(bothPlan.pacmanNames), "linux", "both passes selected pacman names")
assertEq(joined(bothPlan.aurNames), "yay", "both passes selected AUR names")

assertEq(launch.plan("both", {}, {}).ok, false, "both with nothing selected does not launch")
assertEq(launch.validName("linux"), true, "plain package name is valid")
assertEq(launch.validName("-Syu"), false, "flag-like name is rejected")
assertEq(launch.plan(nil, { "linux" }, { "yay" }).error, "choose_target", "missing launch choice does not guess")

if failed > 0 then
	error(tostring(failed) .. " select tests failed")
end
print("select tests passed")
