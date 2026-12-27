-- roles: host guest third
-- Three players see each other in the player list (ui/game/player_board.lua): places before the
-- PvP blind, hidden scores until the first hand, then sorted scores.
-- Run with scripts/run_pair_gitbash.sh trio_player_board (Windows) or run_pair.sh.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
local PLAYERS = #P.roles

local function lobby()
	return MPAPI.get_current_lobby()
end

local function view()
	return PVP.UI.player_board_view()
end

local function row_of(role)
	for _, row in ipairs(view().rows) do
		if row.name:find("pair-" .. role .. "-", 1, true) then return row end
	end
end

local function location_of(role)
	local row = row_of(role)
	return row and row.location or {}
end

-- The name in red: the opponent of this PvP blind, or nobody for the player who sits out.
local duel
local function marked()
	for _, row in ipairs(view().rows) do
		if row.is_target then return row.id end
	end
end

local function shot(name)
	return P.steps({
		run = function()
			P.screenshot(name)
		end,
	}, P.sync(name, 120))
end

return P.steps(
	P.connect(),
	P.only("host", {
		run = function()
			PVP.pvp_create_private_lobby(PVP.GamemodeKey.PVP_NEMESIS)
		end,
	}),
	P.only("host", {
		until_ = function()
			return lobby() and lobby().code and lobby().is_host
		end,
		timeout = 20,
		run = function()
			lobby():set_metadata(PVP.pvp_lobby_metadata(PVP.GamemodeKey.PVP_NEMESIS, PVP.LobbyAccess.PRIVATE))
			P.put("lobby", lobby().code)
		end,
	}),
	P.only({ "guest", "third" }, {
		until_ = function()
			return P.get("lobby") ~= nil
		end,
		timeout = 60,
		run = function()
			PVP.pvp_join_lobby(P.get("lobby"))
		end,
	}),
	{
		until_ = function()
			return lobby() and #lobby():get_players() == PLAYERS
		end,
		timeout = 60,
		run = function(S)
			S.check(true, P.role .. " sees all three players")
		end,
	},
	P.sync("in_lobby"),
	P.only({ "guest", "third" }, {
		run = function()
			G.FUNCS.mp_pvp_toggle_ready()
		end,
	}),
	P.sync("guests_ready"),
	P.only("host", {
		wait = 2,
		run = function()
			PVP.pvp_start_match()
		end,
	}),
	P.reach_blind_select(),
	P.sync("first_blind", 120),
	{
		wait = 2,
		run = function(S)
			S.check(view().shown and view().open, P.role .. " list is open at blind select")
			S.check(#view().rows == PLAYERS, P.role .. " list has every player")
		end,
	},
	shot("1_blind_select"),

	-- One player enters the Small Blind: the other two must both see it.
	P.only("third", {
		run = function()
			P.find_by_callback(G.blind_select_opts.small, "select_blind"):click()
		end,
	}),
	P.only("third", {
		wait = 2,
		until_ = function()
			return G.STATE == G.STATES.SELECTING_HAND
		end,
		timeout = 30,
		run = function(S)
			S.check(view().shown and not view().open, "third list is closed in a normal blind")
		end,
	}),
	P.only({ "host", "guest" }, {
		until_ = function()
			local at = location_of("third")
			return at.type == "loc_playing" and at.blind == "bl_small"
		end,
		timeout = 40,
		run = function(S)
			S.check(true, P.role .. " sees third in the Small Blind")
		end,
	}),
	shot("2_small_blind"),
	P.only("third", {
		run = function()
			G.FUNCS.mp_player_board_toggle()
		end,
	}),
	P.only("third", {
		run = function(S)
			S.check(view().open, "third opens the list during the blind")
			P.screenshot("3_opened_in_blind")
		end,
	}),
	P.only("third", {
		wait = 1,
		run = function()
			G.FUNCS.mp_player_board_toggle()
			G.GAME.blind.chips = 1
			G.hand:add_to_highlighted(G.hand.cards[1], true)
			G.FUNCS.play_cards_from_highlighted()
		end,
	}),
	P.only({ "host", "guest" }, {
		until_ = function()
			return location_of("third").type == "loc_shop"
		end,
		timeout = 90,
		run = function(S)
			S.check(true, P.role .. " sees third in the shop")
			P.screenshot("4_other_in_shop")
		end,
	}),
	P.only("third", P.cash_out()),
	P.only("third", {
		run = function()
			P.screenshot("4_own_shop")
		end,
	}),
	P.sync("shop_seen", 150),
	P.only("third", P.next_round()),
	P.sync("back_at_blind_select", 150),

	-- The host pairs the players when it hears of the new ante, and the boss follows from the
	-- pairing. A real run has the cash out and the shop in between.
	{
		run = function()
			PVP.ACTIONS.set_ante(2)
		end,
	},
	P.sync("ante_reported"),
	{ wait = 2 },
	P.jump_to_pvp(2),
	P.play_pvp_blind(P.steps(
		{
			wait = 1,
			until_ = function()
				return G.STATE == G.STATES.SELECTING_HAND
			end,
			timeout = 90,
			run = function(S)
				local masked = 0
				for _, row in ipairs(view().rows) do
					if row.masked then masked = masked + 1 end
				end
				S.check(view().open, P.role .. " list is open in the PvP blind")
				duel = PVP.current_target_id()
				S.check(marked() == duel, P.role .. " list marks the opponent, if any")
				S.check(masked == PLAYERS - 1, P.role .. " other scores are hidden before the first hand")
			end,
		},
		shot("5_pvp_hidden")
	)),
	{
		wait = 1,
		run = function(S)
			local rows, sorted = view().rows, true
			for i = 2, #rows do
				if PVP.Score.greater(rows[i].score, rows[i - 1].score) then sorted = false end
			end
			S.check(#rows == PLAYERS and rows[1].place == 1, P.role .. " list shows places")
			S.check(sorted, P.role .. " list is sorted by score")
			S.check(marked() == duel, P.role .. " results mark the same opponent")
			for _, role in ipairs(P.roles) do
				S.check(PVP.Score.greater(row_of(role).score, "0"), P.role .. " sees the score of " .. role)
			end
			S.check(row_of("host") == rows[1], P.role .. " sees the host first (it plays five cards)")
		end,
	},
	shot("6_pvp_sorted"),

	-- On to ante 3 the normal way: the new pairing decides who sits out.
	P.next_round(),
	P.sync("ante_3", 150),
	{
		wait = 1,
		run = function(S)
			S.check(G.GAME.round_resets.ante == 3, P.role .. " is in ante 3")
			P.check_boss(S)
			S.check(view().open and not view().rows[1].score, P.role .. " list shows places again")
		end,
	},
	shot("7_next_ante")
)
