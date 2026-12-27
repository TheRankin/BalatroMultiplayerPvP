-- Pure rules for the in-run player list (drawn by ui/game/player_board.lua): what is
-- known about each player, the order of the rows and which of them fit. No UI here.
--
-- What the other players report is kept in PVP.GAME.board, so a new match starts empty:
--   locations[id] = { type = "loc_shop", blind = "bl_big" }   (pvp_location)
--   scores[id]    = score text                               (the PvP blind's sync)
--   own_score     = this player's; PVP.GAME.score is cleared before the results are read

PVP.PlayerBoard = {
	-- Two players already have the opponent's location and score on the HUD.
	MIN_PLAYERS = 3,
	VISIBLE_ROWS = 5,
	Mode = { HIDDEN = "hidden", PROGRESS = "progress", BLIND = "blind", PVP = "pvp" },
}
local Board = PVP.PlayerBoard

local PVP_BLIND = "bl_mp_nemesis"

function Board.state(game)
	game.board = game.board or { locations = {}, scores = {} }
	return game.board
end

-- "loc_shop-bl_big" -> { type = "loc_shop", blind = "bl_big" }
function Board.parse_location(location)
	if type(location) ~= "string" then return nil end
	local kind, blind = location:match("^([^-]+)%-?(.*)$")
	if not kind then return nil end
	return { type = kind, blind = blind ~= "" and blind or nil }
end

function Board.record_location(game, player_id, location)
	local parsed = Board.parse_location(location)
	if parsed and player_id then Board.state(game).locations[player_id] = parsed end
end

function Board.record_score(game, player_id, score)
	if player_id and score ~= nil then Board.state(game).scores[player_id] = PVP.Score.or_zero(score) end
end

function Board.record_own_score(game, score)
	Board.state(game).own_score = PVP.Score.or_zero(score)
end

-- A PvP blind starts: last blind's scores say nothing about this one.
function Board.reset_scores(game)
	local state = Board.state(game)
	state.scores, state.own_score = {}, nil
end

-- What the list shows now. `own` is this player's own location.
function Board.mode(args)
	if not args.in_run or args.disabled or args.player_count < Board.MIN_PLAYERS then return Board.Mode.HIDDEN end
	local own = args.own
	-- A player who sat the PvP blind out keeps `is_pvp` until their next blind, so where they
	-- are comes first.
	if own and own.type ~= "loc_playing" then return Board.Mode.PROGRESS end
	if args.is_pvp or (own and own.blind == PVP_BLIND) then return Board.Mode.PVP end
	return own and Board.Mode.BLIND or Board.Mode.PROGRESS
end

-- One row per player. players: { { id, name, away, catching_up, lives } } in lobby order.
-- In the PvP blind the other scores stay hidden until this player has played a hand
-- (`revealed`), like the blind's own score; only then does the order follow the scores.
function Board.rows(args)
	local pvp = args.mode == Board.Mode.PVP
	local rows = {}
	for i, player in ipairs(args.players) do
		local is_self = player.id == args.self_id
		local row = {
			id = player.id,
			name = player.name,
			index = i,
			is_self = is_self,
			is_target = player.id == args.target_id,
			away = player.away and true or false,
			catching_up = player.catching_up and true or false,
			out = player.lives ~= nil and player.lives <= 0,
		}
		if pvp then
			row.score = PVP.Score.or_zero(is_self and args.state.own_score or args.state.scores[player.id])
			row.masked = not is_self and not args.revealed
		else
			row.location = is_self and args.own_location or args.state.locations[player.id]
		end
		rows[i] = row
	end
	if pvp and args.revealed then
		table.sort(rows, function(a, b)
			if a.out ~= b.out then return b.out end
			local order = PVP.Score.compare(a.score, b.score)
			if order ~= 0 then return order > 0 end
			return a.index < b.index
		end)
		for place, row in ipairs(rows) do
			-- Equal scores share a place.
			local above = rows[place - 1]
			local tied = above and not above.out and PVP.Score.equal(above.score, row.score)
			if not row.out then row.place = tied and above.place or place end
		end
	end
	return rows
end

-- The furthest the list can scroll, and `offset` kept inside it.
function Board.clamp_offset(offset, row_count)
	return math.max(0, math.min(offset, math.max(0, row_count - Board.VISIBLE_ROWS)))
end
