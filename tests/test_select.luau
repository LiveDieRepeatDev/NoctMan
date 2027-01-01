--!nonstrict

local parse = assert(dofile("../pacman-updates/lib/parse.luau"))
local aur = assert(dofile("../pacman-updates/lib/aur.luau"))
local selectLib = assert(dofile("../pacman-updates/lib/select.luau"))
local launch = assert(dofile("../pacman-updates/lib/launch.luau"))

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
assertEq(joined(selectLib.excludedNames(pacmanPackages, unchecked)), "pacman", "unchecked pacman name is ignored")
assertEq(joined(selectLib.excludedNames(yayPackages, unchecked)), "google-chrome", "unchecked AUR name is ignored")

local none = selectLib.setAll(pacmanPackages, {}, false)
assertEq(selectLib.noneSelected(pacmanPackages, none), true, "select all off clears the list")
assertEq(launch.plan("pacman", selectLib.selectedNames(pacmanPackages, none), {}).ok, false, "empty pacman selection does not launch")
assertEq(launch.plan("yay", {}, selectLib.selectedNames(yayPackages, selectLib.setAll(yayPackages, {}, false))).error, "nothing_selected", "empty yay selection does not launch")

local pacmanPlan = launch.plan("pacman", { "linux", "noctalia" }, { "yay" }, { "pacman" }, {})
assertEq(pacmanPlan.ok, true, "pacman plan accepts a partial selection")
assertEq(joined(pacmanPlan.pacmanIgnore), "pacman", "pacman plan ignores unchecked names")
assertEq(pacmanPlan.fullPacman, false, "partial pacman selection is not the bare full command")

local fullPacman = launch.plan("pacman", { "linux", "pacman", "noctalia" }, {}, {}, {})
assertEq(fullPacman.fullPacman, true, "all pacman packages selected uses the original full upgrade")
assertEq(#fullPacman.pacmanIgnore, 0, "full pacman upgrade has no ignore list")

local yayPlan = launch.plan("yay", { "linux" }, { "yay", "noctalia-git" }, {}, { "google-chrome" })
assertEq(joined(yayPlan.aurIgnore), "google-chrome", "yay plan ignores unchecked AUR names")

local fullYay = launch.plan("yay", {}, { "yay", "google-chrome", "noctalia-git" }, {}, {})
assertEq(fullYay.fullAur, true, "all AUR packages selected uses yay -Sua")

local bothPlan = launch.plan("both", { "linux" }, { "yay" }, { "pacman" }, { "google-chrome" })
assertEq(bothPlan.script, "open-both.sh", "both uses the sequential script")
assertEq(joined(bothPlan.pacmanIgnore), "pacman", "both ignores unchecked pacman names")
assertEq(joined(bothPlan.aurIgnore), "google-chrome", "both ignores unchecked AUR names")

assertEq(launch.plan("both", {}, {}, {}, {}).ok, false, "both with nothing selected does not launch")
assertEq(launch.validName("linux"), true, "plain package name is valid")
assertEq(launch.validName("-Syu"), false, "flag-like name is rejected")
assertEq(launch.plan(nil, { "linux" }, { "yay" }, {}, {}).error, "choose_target", "missing launch choice does not guess")
assertEq(launch.ignoreList({ "pacman", "linux" }), "pacman,linux", "ignore list is comma separated")

if failed > 0 then
	error(tostring(failed) .. " select tests failed")
end
print("select tests passed")
