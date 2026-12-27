-- Pure rules for the in-run player list (drawn by ui/game/player_board.lua): what is
-- known about each player, the order of the rows and which of them fit. No UI here.
--
-- What the other players report is kept in PVP.GAME.board, so a new match starts empty:
--   locations[id] = { type = "loc_shop", blind = "bl_big", ante = 2 }   (pvp_location)
--   scores[id]    = score text                                         (the PvP blind's sync)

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
function Board.parse_location(location, ante)
	if type(location) ~= "string" then return nil end
	local kind, blind = location:match("^([^-]+)%-?(.*)$")
	if not kind then return nil end
	return { type = kind, blind = blind ~= "" and blind or nil, ante = tonumber(ante) }
end

function Board.record_location(game, player_id, location, ante)
	local parsed = Board.parse_location(location, ante)
	if parsed and player_id then Board.state(game).locations[player_id] = parsed end
end

function Board.record_score(game, player_id, score)
	if player_id and score ~= nil then Board.state(game).scores[player_id] = PVP.Score.or_zero(score) end
end

-- A PvP blind starts: last blind's scores say nothing about this one.
function Board.reset_scores(game)
	Board.state(game).scores = {}
end

-- What the list shows now. `own` is this player's own location.
function Board.mode(args)
	if not args.in_run or args.disabled or args.player_count < Board.MIN_PLAYERS then return Board.Mode.HIDDEN end
	if args.is_pvp or (args.own and args.own.type == "loc_playing" and args.own.blind == PVP_BLIND) then
		return Board.Mode.PVP
	end
	if args.own and args.own.type == "loc_playing" then return Board.Mode.BLIND end
	return Board.Mode.PROGRESS
end

-- "small", "big", "pvp" or "boss"; nil when the blind is not known.
function Board.blind_kind(blind)
	if not blind then return nil end
	if blind == "bl_small" then return "small" end
	if blind == "bl_big" then return "big" end
	if blind == PVP_BLIND then return "pvp" end
	return "boss"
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
			row.score = PVP.Score.or_zero(is_self and args.own_score or args.state.scores[player.id])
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
