-- roles: host guest third
-- One of three players closes the game in the middle of a match, opens it again and gets back in.
-- The others must see them leave and return, and the next PvP blind must count for all three.
--   bash scripts/run_pair_gitbash.sh trio_reconnect
--   BMP_VICTIM=host bash scripts/run_pair_gitbash.sh trio_reconnect    (guest is the default)
--   BMP_AT=pvp bash scripts/run_pair_gitbash.sh trio_reconnect
--
--   BMP_AT      shop   closes in the shop after losing the Small Blind (default)
--               pvp    closes in the PvP blind after one hand; the others play a hand meanwhile
--
-- The seat arrives while the intro still plays, and the intro is then clicked away: the scenario
-- runner skips the intro, so the reopened game puts itself back in it first.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local victim = os.getenv("BMP_VICTIM") or "guest"
local at = os.getenv("BMP_AT") or "shop"
assert(at == "shop" or at == "pvp", "unknown BMP_AT " .. at)
local is_victim = P.role == victim
local others = {}
for _, role in ipairs(P.roles) do
	if role ~= victim then others[#others + 1] = role end
end
assert(#others == #P.roles - 1, "unknown BMP_VICTIM " .. victim)
-- Stays in the Small Blind meanwhile, so the victim must learn that place again.
local waiting = others[#others]

local function row_of(role)
	for _, row in ipairs(PVP.UI.player_board_view().rows) do
		if row.name:find("pair-" .. role .. "-", 1, true) then return row end
	end
	return {}
end

local function location_of(role)
	return (row_of(role).location or {}).type
end

local function shot(name)
	return {
		run = function()
			P.screenshot(name)
		end,
	}
end

-- Changes the target score, which a rejoin cannot replay: only for after the reconnect.
local function win_small_blind()
	return P.steps({
		wait = 1,
		until_ = function()
			return G.STATE == G.STATES.SELECTING_HAND and not P.locked()
		end,
		timeout = 30,
		run = function()
			G.GAME.blind.chips = 1
			G.hand:add_to_highlighted(G.hand.cards[1], true)
			G.FUNCS.play_cards_from_highlighted()
		end,
	}, P.cash_out())
end

local function enter_small_blind()
	return {
		run = function()
			P.find_by_callback(G.blind_select_opts.small, "select_blind"):click()
		end,
	}
end

-- To the shop with real buttons only: a rejoin replays them to rebuild the run. The blind is
-- lost, so the lost life must come back too.
local function lose_small_blind()
	return P.steps(
		P.play_until(function()
			return G.STATE == G.STATES.SHOP and P.shop_settled()
		end, true),
		{
			wait = 2,
			run = function(S)
				S.check(PVP.GAME.lives == PVP.LOBBY.config.starting_lives - 1, P.role .. " lost a life in the Small Blind")
			end,
		}
	)
end

local function kept_state()
	local state = ("money=%s lives=%s ante=%s"):format(
		tostring(G.GAME.dollars),
		tostring(PVP.GAME.lives),
		tostring(G.GAME.round_resets.ante)
	)
	if at == "shop" then return state end
	return ("%s score=%s hands=%s"):format(
		state,
		PVP.Score.from_game_value(G.GAME.chips),
		tostring(G.GAME.current_round.hands_left)
	)
end

local function in_boss()
	return G.STATE == G.STATES.SELECTING_HAND and G.GAME.blind.boss and not P.locked()
end

local function hands_played()
	return G.GAME.round_resets.hands - G.GAME.current_round.hands_left
end

-- Everyone to the PvP blind the victim plays in. The pairing is random: a victim who sits out
-- ante 1 has an opponent in ante 2, as nobody sits out twice in a row.
local function reach_victims_pvp()
	return P.steps(
		P.play_until(in_boss),
		{
			run = function()
				if is_victim then P.put("paired", PVP.is_byed() and "no" or "yes") end
			end,
		},
		P.sync("first_boss", 180),
		P.play_until(function()
			return P.get("paired") == "yes" or (G.GAME.round_resets.ante == 2 and in_boss())
		end),
		P.sync("victims_pvp", 180)
	)
end

-- Plays until `hands` hands of this blind are gone and tells the others the score.
local function play_hands(hands)
	local settled_at
	return P.steps(
		P.play_until(function()
			if hands_played() < hands then return false end
			-- The hand may still be scoring: the state changes a few frames after the play.
			if not in_boss() then
				settled_at = nil
				return false
			end
			settled_at = settled_at or love.timer.getTime()
			return love.timer.getTime() - settled_at >= 1.5
		end, false, function()
			return hands_played() >= hands
		end),
		{
			run = function(S)
				S.check(hands_played() == hands, P.role .. " played " .. hands .. " hand(s)")
				P.put("score." .. P.role, PVP.Score.from_game_value(G.GAME.chips))
			end,
		}
	)
end

-- The scenario runner closes the game like the window's X does, and the shell opens it again.
local function close_game()
	return P.steps({
		wait = 3,
		run = function()
			P.put("kept_state", kept_state())
			P.put("relaunch", 2)
			P.put("kill", P.role)
			love.event.quit()
		end,
	}, {
		until_ = function()
			return false
		end,
		timeout = 30,
	})
end

local function reconnect_button()
	return P.find_by_callback(G.OVERLAY_MENU, "mpapi_reconnect_prompt_reconnect")
end

local function reopen()
	return P.steps(
		P.connect(),
		{
			until_ = reconnect_button,
			timeout = 30,
			run = function()
				-- What a click during the intro does (vanilla Controller:queue_L_cursor_press).
				G:delete_run()
				G:main_menu()
			end,
		},
		{
			wait = 2,
			until_ = function()
				return reconnect_button() or P.find_by_callback(G.OVERLAY_MENU, "mpapi_seat_held_rejoin")
			end,
			timeout = 30,
			run = function(S)
				local own = reconnect_button()
				P.note(own and "MPAPI's own prompt survived the intro" or "the seat was offered again on the menu")
				S.check(true, P.role .. " is offered the seat on the main menu")
				P.screenshot("2_seat_offered")
				local button = own or P.find_by_callback(G.OVERLAY_MENU, "mpapi_seat_held_rejoin")
				P.put("rejoin_clicked", 1)
				button:click()
			end,
		},
		{
			until_ = function()
				local lobby = MPAPI.get_current_lobby()
				return lobby and lobby.code == P.get("lobby") and not lobby._catching_up and G.STAGE == G.STAGES.RUN
			end,
			timeout = 120,
			run = function(S)
				S.check(true, P.role .. " is back in the match")
			end,
		},
		{
			wait = 4,
			run = function(S)
				local before, after = P.get("kept_state"), kept_state()
				S.check(before == after, ("run kept: before %s, after %s"):format(before, after))
				if at == "shop" then
					S.check(G.STATE == G.STATES.SHOP, P.role .. " is in the shop again")
				else
					S.check(in_boss() and PVP.is_pvp_boss(), P.role .. " is in the PvP blind again")
					S.check(
						PVP.GAME.score == P.get("score." .. P.role),
						"own score known before the next hand: " .. tostring(PVP.GAME.score)
					)
				end
				S.check(not G.OVERLAY_MENU, "no menu left open over the run")
				P.screenshot("3_back")
			end,
		}
	)
end

local function watch_victim(meanwhile)
	return P.steps(
		{
			until_ = function()
				return row_of(victim).away
			end,
			timeout = 120,
			run = function(S)
				S.check(true, P.role .. " list shows " .. victim .. " offline")
				P.screenshot("1_offline")
			end,
		},
		meanwhile or {},
		{
			until_ = function()
				local row = row_of(victim)
				return row.id and not row.away and not row.catching_up
			end,
			timeout = 180,
			run = function(S)
				S.check(true, P.role .. " list shows " .. victim .. " back")
			end,
		}
	)
end

local function check_places()
	return P.steps(P.sync("back", 180), {
		wait = 3,
		run = function(S)
			local board = PVP.UI.player_board_view()
			S.check(#board.rows == #P.roles, P.role .. " list has every player")
			S.check(location_of(victim) == "loc_shop", P.role .. " sees " .. victim .. " in the shop")
			S.check(location_of(waiting) == "loc_playing", P.role .. " sees " .. waiting .. " in the Small Blind")
		end,
	}, shot("4_places"), P.sync("places", 60))
end

-- The match goes on: everyone plays the PvP blind of ante 2.
local function play_pvp()
	return P.steps(
		P.only(waiting, win_small_blind()),
		P.only({ victim, waiting }, P.next_round()),
		P.sync("at_blind_select", 180),
		{
			run = function()
				PVP.ACTIONS.set_ante(2)
			end,
		},
		P.sync("ante_reported"),
		{ wait = 2 },
		P.jump_to_pvp(2),
		P.play_pvp_blind(),
		{
			wait = 1,
			run = function(S)
				for _, role in ipairs(P.roles) do
					local score = row_of(role).score
					S.check(score and PVP.Score.greater(score, "0"), P.role .. " sees the score of " .. role)
				end
			end,
		},
		shot("5_pvp_scores"),
		P.sync("pvp_done", 180),
		P.next_round(),
		P.sync("ante_3", 180),
		{
			wait = 1,
			run = function(S)
				S.check(G.GAME.round_resets.ante == 3, P.role .. " is in ante 3")
				P.check_boss(S)
			end,
		}
	)
end

-- Every game shows the scores of the interrupted PvP blind, also the hand played meanwhile.
local function check_scores()
	return P.steps(P.sync("back", 180), {
		wait = 3,
		run = function(S)
			for _, role in ipairs(P.roles) do
				local shown, played = row_of(role).score, P.get("score." .. role)
				S.check(
					shown and played and PVP.Score.equal(shown, played),
					("%s sees %s for %s, played %s"):format(P.role, tostring(shown), role, tostring(played))
				)
			end
			P.put("lives_before." .. P.role, PVP.GAME.lives)
			if not is_victim and not PVP.is_byed() then P.put("opponent", P.role) end
		end,
	}, shot("4_scores"), P.sync("scores", 60))
end

-- The interrupted blind is played out, and one of its two players loses one life.
local function finish_pvp()
	local ante
	return P.steps(
		P.play_until(function()
			ante = ante or G.GAME.round_resets.ante
			return G.GAME.round_resets.ante > ante and G.STATE == G.STATES.BLIND_SELECT
		end),
		{
			wait = 2,
			run = function()
				P.put("lives_after." .. P.role, PVP.GAME.lives)
				P.put("final." .. P.role, PVP.GAME.board and PVP.GAME.board.own_score or "0")
			end,
		},
		P.sync("resolved", 180),
		{
			run = function(S)
				S.check(true, P.role .. " is in ante " .. G.GAME.round_resets.ante)
				local lost = 0
				for _, role in ipairs({ victim, P.get("opponent") }) do
					lost = lost + tonumber(P.get("lives_before." .. role)) - tonumber(P.get("lives_after." .. role))
				end
				if PVP.Score.equal(P.get("final." .. victim), P.get("final." .. P.get("opponent"))) then
					P.note("the PvP blind was a tie, lives lost: " .. lost)
				else
					S.check(lost == 1, "one life lost in the interrupted PvP blind: " .. lost)
				end
			end,
		},
		shot("5_next_ante")
	)
end

if os.getenv("BMP_REJOIN") == "1" then
	-- Back into the intro, before the server's answer about the seat arrives.
	if G.MAIN_MENU_UI then
		G.MAIN_MENU_UI:remove()
		G.MAIN_MENU_UI = nil
	end
	G.STATE = G.STATES.SPLASH
	if at == "pvp" then return P.steps(reopen(), check_scores(), finish_pvp()) end
	return P.steps(reopen(), check_places(), play_pvp())
end

local function configure(config)
	if at == "pvp" then config.pvp_start_round = 1 end
end

local start = P.steps(
	P.connect(),
	P.group_match(PVP.GamemodeKey.PVP_NEMESIS, configure),
	P.reach_blind_select(),
	P.sync("started", 120)
)
if at == "pvp" then
	start = P.steps(start, reach_victims_pvp(), play_hands(1), P.sync("ready_to_close", 120))
	if is_victim then return P.steps(start, close_game()) end
	return P.steps(start, watch_victim(play_hands(2)), check_scores(), finish_pvp())
end
if is_victim then return P.steps(start, lose_small_blind(), P.sync("ready_to_close", 120), close_game()) end
return P.steps(
	start,
	P.role == waiting and enter_small_blind() or {},
	P.sync("ready_to_close", 120),
	watch_victim(),
	check_places(),
	play_pvp()
)
