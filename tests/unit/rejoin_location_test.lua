-- Plain Lua test for lib/rejoin.lua's resumed hook: a returning player reports where they are
-- and has their own PvP score back.
-- Run from the repo root: luajit tests/unit/rejoin_location_test.lua
local hooks, sent
MPAPI = { playback = { register_rejoin_hooks = function(_, h) hooks = h end } }
PVP = {
	id = "MultiplayerPvP",
	GAME = {},
	is_pvp_boss = function() return G.GAME.blind.config.blind.key == "bl_mp_nemesis" end,
	Score = { from_game_value = tostring },
	PlayerBoard = { record_own_score = function(game, score) game.own_score = score end },
	ACTIONS = { set_location = function(location, blind) sent = location .. "/" .. tostring(blind) end },
}
G = { STATES = { BLIND_SELECT = 7, SHOP = 5, SELECTING_HAND = 1, PACK = 9 } }
dofile("lib/rejoin.lua")

local failures = 0
local function check(name, state, shop, key, want)
	G.STATE, G.shop, sent = state, shop, nil
	G.GAME = { blind = { config = { blind = { key = key } } } }
	PVP.GAME.location = "loc_selecting-bl_small" -- What the Run save restored.
	hooks.resumed()
	if sent ~= want or PVP.GAME.location ~= nil then
		failures = failures + 1
		print(("FAIL %s: sent %s, want %s"):format(name, tostring(sent), want))
	else
		print("ok   " .. name)
	end
end
check("blind select", 7, nil, "bl_small", "loc_selecting/nil")
check("shop", 5, {}, "bl_small", "loc_shop/nil")
check("a pack opened in the shop", 9, {}, "bl_small", "loc_shop/nil")
check("in a blind", 1, nil, "bl_mp_nemesis", "loc_playing/bl_mp_nemesis")
check("a pack from a skipped blind", 9, nil, nil, "loc_selecting/nil")

local function check_score(name, key, end_pvp, want_own, want_score)
	G.STATE = 1
	G.GAME = { chips = 16, blind = { config = { blind = { key = key } } } }
	PVP.GAME = { end_pvp = end_pvp }
	hooks.resumed()
	if PVP.GAME.own_score ~= want_own or PVP.GAME.score ~= want_score then
		failures = failures + 1
		print(("FAIL %s: own %s, score %s"):format(name, tostring(PVP.GAME.own_score), tostring(PVP.GAME.score)))
	else
		print("ok   " .. name)
	end
end
check_score("own score in the PvP blind", "bl_mp_nemesis", false, "16", "16")
check_score("own score once the blind is decided", "bl_mp_nemesis", true, "16", nil)
check_score("no PvP score in another blind", "bl_small", false, nil, nil)
if failures > 0 then os.exit(1) end
print("all passed")
