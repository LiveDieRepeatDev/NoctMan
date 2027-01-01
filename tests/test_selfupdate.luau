--!nonstrict

local selfupdate = assert(dofile("../NoctMan/lib/selfupdate.luau"))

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
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "bbb" }), true, "same version newer commit")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.2.0", commit = "aaa" }), false, "same version and commit")
assertEq(selfupdate.isNewer({ version = "1.2.0" }, { version = "1.2.0", commit = "bbb" }), false, "unknown local commit does not force an update")
assertEq(selfupdate.isNewer({ version = "1.2.0", commit = "aaa" }, { version = "1.1.1", commit = "6fb13f3" }), false, "older remote version is not newer")
assertEq(selfupdate.isDowngrade("1.2.0", "1.1.1"), true, "1.1.1 is a downgrade from 1.2.0")
assertEq(selfupdate.shouldInstall({ version = "1.2.0", commit = "aaa" }, { version = "1.1.1", commit = "6fb13f3" }), false, "do not install an older remote version")
assertEq(selfupdate.shouldInstall({ version = "1.1.1" }, { version = "1.2.0", commit = "abc" }), true, "install a newer remote version")
assertEq(selfupdate.CLONE_URL, "https://github.com/LiveDieRepeatDev/NoctMan.git", "clone url")

if failed > 0 then
	error(tostring(failed) .. " self-update tests failed")
end
print("self-update tests passed")
