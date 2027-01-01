--!nonstrict

local display = assert(dofile("../pacman-updates/lib/display.luau"))

local failed = 0

local function assertEq(actual, expected, label)
	if actual ~= expected then
		failed = failed + 1
		print("FAIL " .. label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	else
		print("ok   " .. label)
	end
end

local clear = { phase = "ready", count = 0 }
local pacmanPending = { phase = "ready", count = 3 }
local aurPending = { phase = "ready", count = 2 }

assertEq(display.bothClear(clear, clear), true, "both zero is the clear state")
assertEq(display.barText(clear, clear, true), "", "both zero hides the counts")
assertEq(display.glyph(clear, clear, "package"), "square-check", "both zero uses a checked box")

assertEq(display.barText(pacmanPending, clear, true), "3 · ✓", "pacman pending and AUR clear")
assertEq(display.barText(clear, aurPending, true), "✓ · 2", "pacman clear and AUR pending")
assertEq(display.barText(pacmanPending, aurPending, true), "3 · 2", "both counts shown")
assertEq(display.bothClear(pacmanPending, clear), false, "one pending side is not the zero state")

if failed > 0 then
	error(tostring(failed) .. " display tests failed")
end
print("display tests passed")
