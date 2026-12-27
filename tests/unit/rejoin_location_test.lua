-- Plain Lua test for lib/rejoin.lua's resumed hook: a returning player reports where they are.
-- Run from the repo root: luajit tests/unit/rejoin_location_test.lua
local hooks, sent
MPAPI = { playback = { register_rejoin_hooks = function(_, h) hooks = h end } }
PVP = {
	id = "MultiplayerPvP",
	GAME = {},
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
if failures > 0 then os.exit(1) end
print("all passed")
