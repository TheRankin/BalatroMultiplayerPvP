-- Plain Lua test for pvp_api/held_seat.lua: the seat kept through a restart is offered on the main menu.
-- Run from the repo root: luajit tests/unit/held_seat_test.lua
local failures, offers, on_state, lobby = 0, 0, nil, nil
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local answers = 0
local function boot()
	offers, lobby, answers = 0, nil, 0
	local function answer() answers = answers + 1 end
	G = {
		STAGES = { MAIN_MENU = 1, RUN = 2 },
		STATES = { MENU = 11, SPLASH = 13 },
		STAGE = 1,
		STATE = 13,
		FUNCS = { mpapi_reconnect_prompt_reconnect = answer, mpapi_reconnect_prompt_leave = answer },
	}
	Game = { update = function() end }
	PVP = { match_log = function() end }
	MPAPI = {
		ConnectionState = { CONNECTED = "connected" },
		on_connection_state_change = function(fn) on_state = fn end,
		get_current_lobby = function() return lobby end,
		_internal = { offer_held_seat = function() offers = offers + 1 end },
	}
	dofile("pvp_api/held_seat.lua")
end
local function menu() G.STATE, G.MAIN_MENU_UI = G.STATES.MENU, {} end
local function frames() for _ = 1, 3 do Game:update(0) end end
local seat = { reconnected_lobby = { code = "ABC" } }

boot()
on_state("connected", {})
menu()
frames()
check("no seat, no prompt", offers, 0)

boot()
on_state("connected", {})
on_state("connected", seat)
frames()
check("not during the intro", offers, 0)
menu()
frames()
check("offered once on the menu", offers, 1)

boot()
menu()
on_state("connected", seat)
frames()
check("login after the menu: MPAPI's own prompt is enough", offers, 0)

boot()
on_state("connected", seat)
menu()
G.OVERLAY_MENU = {}
frames()
check("waits behind another overlay", offers, 0)
G.OVERLAY_MENU = nil
frames()
check("offered once it closes", offers, 1)

for _, name in ipairs({ "mpapi_reconnect_prompt_reconnect", "mpapi_reconnect_prompt_leave" }) do
	boot()
	on_state("connected", seat)
	menu()
	G.OVERLAY_MENU = {}
	frames()
	G.FUNCS[name]()
	G.OVERLAY_MENU = nil
	frames()
	check(name .. " still runs", answers, 1)
	check(name .. " is not asked again", offers, 0)
end

boot()
on_state("connected", seat)
lobby = {}
frames()
lobby = nil
menu()
frames()
check("already back in a lobby", offers, 0)

if failures > 0 then
	print(failures .. " failed")
	os.exit(1)
end
print("all passed")
