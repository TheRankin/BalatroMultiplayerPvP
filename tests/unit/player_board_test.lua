-- Plain Lua test for lib/player_board.lua: what the in-run player list shows and in which order.
-- Run from the repo root: luajit tests/unit/player_board_test.lua
PVP = {
	Score = {
		ZERO = "0",
		or_zero = function(s) return tonumber(s) and tostring(s) or "0" end,
		compare = function(a, b)
			a, b = tonumber(a), tonumber(b)
			return a > b and 1 or a < b and -1 or 0
		end,
		equal = function(a, b) return tonumber(a) == tonumber(b) end,
	},
}
dofile("lib/player_board.lua")
local B = PVP.PlayerBoard
local Mode = B.Mode

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

-- Locations
local at = B.parse_location("loc_shop-bl_big")
check("location type", at.type, "loc_shop")
check("location blind", at.blind, "bl_big")
check("a location without a blind", B.parse_location("loc_ready-").blind, nil)
check("a malformed location is ignored", B.parse_location(nil), nil)

-- Mode
local function mode(changes)
	local args = { in_run = true, player_count = 3, own = B.parse_location("loc_shop-bl_big") }
	for key, value in pairs(changes) do args[key] = value end
	return B.mode(args)
end
check("shop: progress", mode({}), Mode.PROGRESS)
check("no location yet: progress", B.mode({ in_run = true, player_count = 3 }), Mode.PROGRESS)
check("two players", mode({ player_count = 2 }), Mode.PROGRESS)
check("alone in the lobby", mode({ player_count = 1 }), Mode.HIDDEN)
check("outside a run", mode({ in_run = false }), Mode.HIDDEN)
check("a ruleset that hides locations", mode({ disabled = true }), Mode.HIDDEN)
check("normal blind: closed", mode({ own = B.parse_location("loc_playing-bl_small") }), Mode.BLIND)
check("sitting out the PvP blind", mode({ is_pvp = true, own = B.parse_location("loc_playing-bl_window") }), Mode.PVP)
check("PvP blind before any location is known", B.mode({ in_run = true, player_count = 3, is_pvp = true }), Mode.PVP)
check("shop after sitting out", mode({ is_pvp = true }), Mode.PROGRESS)
check("blind select after sitting out", mode({ is_pvp = true, own = B.parse_location("loc_selecting-bl_small") }), Mode.PROGRESS)
check("PvP blind until the shop", mode({ own = B.parse_location("loc_playing-bl_mp_nemesis") }), Mode.PVP)

-- Rows
local game = {}
B.record_location(game, "ann", "loc_playing-bl_small")
B.record_location(game, "bob", "loc_shop-bl_big")
B.record_score(game, "ann", "300")
B.record_score(game, "bob", "4500")
B.record_own_score(game, "900")
game.score = nil -- What the end of a PvP blind does, before the results are read.
local players = { { id = "ann", lives = 4 }, { id = "me", lives = 4 }, { id = "bob", lives = 4 }, { id = "cy", lives = 0 } }

local function rows(changes)
	local args = {
		players = players, state = B.state(game), self_id = "me", target_id = "bob",
		own_location = B.parse_location("loc_selecting-bl_big"), mode = Mode.PVP, revealed = true,
	}
	for key, value in pairs(changes or {}) do args[key] = value end
	return B.rows(args)
end
local function order(list)
	local ids = {}
	for i, row in ipairs(list) do ids[i] = row.id end
	return table.concat(ids, " ")
end

local progress = rows({ mode = Mode.PROGRESS })
check("before PvP: lobby order", order(progress), "ann me bob cy")
check("before PvP: everyone's place, not only the target's", progress[1].location.blind, "bl_small")
check("before PvP: own place", progress[2].location.type, "loc_selecting")
check("before PvP: no scores", progress[1].score, nil)
check("the opponent is marked", progress[3].is_target, true)

local hidden = rows({ revealed = false })
check("before the first hand: order gives nothing away", order(hidden), "ann me bob cy")
check("before the first hand: others are hidden", hidden[3].masked, true)
check("before the first hand: own score is not", hidden[2].masked, false)
check("before the first hand: no places", hidden[1].place, nil)

local sorted = rows()
check("after the first hand: highest first, players who are out last", order(sorted), "bob me ann cy")
check("first place", sorted[1].place, 1)
check("own score stays after the blind", sorted[2].score, "900")
check("a player who is out has no place", sorted[4].place, nil)

B.record_score(game, "ann", "4500")
local tied = rows()
check("a tie keeps the lobby order", order(tied), "ann bob me cy")
check("a tie shares the place", tied[2].place, 1)
check("the place after a tie", tied[3].place, 3)

B.reset_scores(game)
check("a new PvP blind starts at 0", rows()[2].score, "0")
check("a new PvP blind keeps the locations", B.state(game).locations.ann.blind, "bl_small")

-- Scrolling
check("short list does not scroll", B.clamp_offset(3, 5), 0)
check("eight players scroll by three at most", B.clamp_offset(9, 8), 3)
check("not above the top", B.clamp_offset(-1, 8), 0)

if failures > 0 then
	print(failures .. " failed")
	os.exit(1)
end
print("all passed")
