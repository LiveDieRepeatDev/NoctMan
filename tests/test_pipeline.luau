--!nonstrict

local pipeline = assert(dofile("../pacman-updates/lib/pipeline.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

local state = pipeline.new()
assertEq(pipeline.start(state), "pacman", "cycle starts with pacman")
assertEq(state.pacman, "running", "pacman is running")
assertEq(state.yay, "waiting", "yay waits for pacman")
assertEq(pipeline.canStartYay(state), false, "yay cannot start while pacman is running")
assertEq(pipeline.start(state), nil, "second start is refused while busy")

assertEq(pipeline.pacmanFinished(state), "yay", "yay starts only after pacman finishes")
assertEq(state.pacman, "done", "pacman is done")
assertEq(state.yay, "running", "yay is running")
assertEq(pipeline.yayFinished(state), true, "yay finish closes the cycle")
assertEq(pipeline.busy(state), false, "cycle is idle after yay")

local failedPacman = pipeline.new()
pipeline.start(failedPacman)
assertEq(pipeline.pacmanFinished(failedPacman), "yay", "failed pacman check still unblocks yay")

local order = {}
local sim = pipeline.new()
table.insert(order, pipeline.start(sim))
table.insert(order, "pacman-finished")
table.insert(order, pipeline.pacmanFinished(sim))
table.insert(order, "yay-finished")
pipeline.yayFinished(sim)
assertEq(table.concat(order, ","), "pacman,pacman-finished,yay,yay-finished", "startup scheduled and recheck order")

local retry = pipeline.new()
pipeline.start(retry)
pipeline.pacmanFinished(retry)
pipeline.yayFinished(retry)
assertEq(pipeline.shouldRetryAur({
	busy = pipeline.busy(retry),
	pacmanOk = true,
	aurOk = false,
	aurFailed = true,
	aurError = "yay timed out",
	attempts = 0,
	nowMs = 1000,
	nextRetryMs = 1000,
}), true, "failed yay retries after pacman succeeded")
assertEq(pipeline.aurRetryDelayMs(1), 30000, "first aur retry waits 30s")
assertEq(pipeline.aurRetryDelayMs(2), 60000, "second aur retry waits 60s")
assertEq(pipeline.aurRetryDelayMs(3), 120000, "third aur retry waits 120s")
assertEq(pipeline.shouldRetryAur({
	busy = false,
	pacmanOk = true,
	aurFailed = true,
	aurError = "yay timed out",
	attempts = 0,
	nowMs = 1000,
	nextRetryMs = 31000,
}), false, "aur retry waits for the backoff")
assertEq(pipeline.shouldRetryAur({
	busy = false,
	pacmanOk = true,
	aurFailed = true,
	aurError = "yay timed out",
	attempts = 3,
	nowMs = 999999,
	nextRetryMs = 0,
}), false, "aur retry stops after the attempt limit")
assertEq(pipeline.startAurRetry(retry), "yay", "aur retry starts yay without a new pacman check")
assertEq(retry.pacman, "done", "aur retry keeps pacman finished first")
assertEq(pipeline.shouldRetryAur({
	busy = false,
	pacmanOk = true,
	aurOk = false,
	aurFailed = true,
	aurError = "yay not found; install yay",
}), false, "missing yay is not retried every tick")
assertEq(pipeline.shouldRetryAur({
	busy = true,
	pacmanOk = true,
	aurFailed = true,
	aurError = "yay timed out",
}), false, "aur retry waits until the current check is idle")

if failed > 0 then
	error(tostring(failed) .. " pipeline tests failed")
end
print("pipeline tests passed")
