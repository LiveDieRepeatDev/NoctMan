--!nonstrict

local selfupdate = assert(dofile("../pacman-updates/lib/selfupdate.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

assertEq(selfupdate.parseVersion('version = "1.2.0"\n'), "1.2.0", "parse plugin.toml version")
assertEq(selfupdate.compareVersion("1.2.0", "1.1.1"), 1, "1.2.0 is newer than 1.1.1")
assertEq(selfupdate.compareVersion("1.1.1", "1.2.0"), -1, "1.1.1 is older than 1.2.0")
assertEq(selfupdate.compareVersion("1.2.0", "1.2.0"), 0, "equal versions")

local release = selfupdate.parseRelease('{"tag_name":"v1.3.0","name":"NoctMan 1.3.0"}')
assertEq(release.kind, "release", "release kind")
assertEq(release.version, "1.3.0", "release version strips v")
assertEq(selfupdate.parseRelease("[]"), nil, "empty release list")
assertEq(selfupdate.parseRelease('{"message":"Not Found"}'), nil, "missing release")

local commit = selfupdate.parseCommit('{"sha":"6fb13f3fd9723999486b20eb734357f45c90aa2e"}')
assertEq(commit.sha, "6fb13f3fd9723999486b20eb734357f45c90aa2e", "parse commit sha")

assertEq(selfupdate.isNewer({ version = "1.1.1" }, { version = "1.2.0", commit = "abc" }), true, "newer remote version")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "bbb" }), false, "same version different commit is not newer without ancestry")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "bbb", descendant = true }), true, "same version descendant commit is newer")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "aaa", descendant = true }), false, "same version and commit")
assertEq(selfupdate.isNewer({ version = "1.2.0" }, { version = "1.2.0", commit = "bbb", descendant = true }), false, "unknown local commit does not force an update")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.1.1", commit = "6fb13f3" }), false, "older remote version is not newer")
assertEq(selfupdate.isDowngrade("1.2.0", "1.1.1"), true, "1.1.1 is a downgrade from 1.2.0")
assertEq(selfupdate.shouldInstall({ version = "1.2.0", commit = "aaa" }, { version = "1.1.1", commit = "6fb13f3" }), false, "do not install an older remote version")
assertEq(selfupdate.shouldInstall({ version = "1.1.1" }, { version = "1.2.0", commit = "abc" }), true, "install a newer remote version")
assertEq(selfupdate.shouldInstall({ version = "1.2.0" }, { version = "1.2.1", commit = "fix" }), true, "unknown commit still installs a higher patch version")
assertEq(selfupdate.shouldInstall({ version = "1.2.0", commit = "newer" }, { version = "1.2.0", commit = "older", descendant = false }), false, "same-version older commit is refused")
assertEq(selfupdate.shouldInstall({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "zzz", descendant = false }), false, "same-version unrelated commit is refused")
assertEq(selfupdate.shouldInstall({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "bbb", descendant = true }), true, "same-version descendant commit is installed")

local release = { kind = "release", tag = "v1.2.0", version = "1.2.0", ref = "v1.2.0" }
local bound = selfupdate.bindRelease(release, "releasecommitsha", "latestmainsha")
assertEq(bound.ref, "releasecommitsha", "release archive uses the tag commit")
assertEq(bound.commit, "releasecommitsha", "recorded release commit is the tag commit")
assertEq(bound.ref == "latestmainsha", false, "release is not labeled with the latest main SHA")
assertEq(selfupdate.shouldInstall(
	{ version = "1.2.0", commit = "latestmainsha" },
	{ version = "1.2.0", ref = "releasecommitsha", commit = "releasecommitsha", descendant = false }
), false, "newer same-version main is not replaced by an older release")
assertEq(selfupdate.shouldInstall(
	{ version = "1.2.0", commit = "installed" },
	{ version = "1.2.0", ref = "v1.2.0", commit = "releasecommitsha", descendant = true }
), false, "archive ref and recorded commit must be the same SHA")

assertEq(selfupdate.shouldAdoptRemoteCommit(nil, "1.2.0", "1.2.0"), false, "unknown installed commit is not recorded as current")
assertEq(selfupdate.shouldInstall(
	{ version = "1.2.0" },
	{ version = "1.2.0", ref = "abc", commit = "abc", descendant = true }
), false, "unknown installed commit does not install a same-version remote")
assertEq(selfupdate.shouldInstall(
	{ version = "1.1.1" },
	{ version = "1.2.0", ref = "abc", commit = "abc" }
), true, "unknown installed commit still installs a higher version")

local ahead = selfupdate.parseCompare('{"status":"ahead","ahead_by":2,"behind_by":0}')
assertEq(selfupdate.isDescendant(ahead), true, "compare status ahead is a descendant")
local behind = selfupdate.parseCompare('{"status":"behind","ahead_by":0,"behind_by":3}')
assertEq(selfupdate.isDescendant(behind), false, "compare status behind is an older commit")
local diverged = selfupdate.parseCompare('{"status":"diverged","ahead_by":1,"behind_by":1}')
assertEq(selfupdate.isDescendant(diverged), false, "compare status diverged is unrelated")
assertEq(selfupdate.isDescendant(selfupdate.parseCompare('{"message":"Not Found"}')), false, "missing compare cannot prove ancestry")
local compact = '{"status":"ahead","ahead_by":1,"behind_by":0,"files":[{"filename":"pacman-updates/plugin.toml","status":"modified"}]}'
local compactCompare = selfupdate.parseCompare(compact)
assertEq(compactCompare.status, "ahead", "compact compare JSON uses the top-level status")
assertEq(selfupdate.isDescendant(compactCompare), true, "compact descendant compare is accepted")
assertEq(selfupdate.CLONE_URL, "https://github.com/LiveDieRepeatDev/NoctMan.git", "clone url")
assertEq(selfupdate.tomlUrl("main"), "https://raw.githubusercontent.com/LiveDieRepeatDev/NoctMan/main/pacman-updates/plugin.toml", "plugin.toml url uses the pacman-updates folder")

if failed > 0 then
	error(tostring(failed) .. " self-update tests failed")
end
print("self-update tests passed")
