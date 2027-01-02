ParkourXP = {
	roll = 3,
	sidestepleft = 1,
	sidestepright = 1,
	slide = 1,
	vault = 2,
	climb = 4,
	wallrunh = 2,
	springboard = 2,
	wallrunv = 2,
	coil = 1,
	swingbar = 4,
	step = 1
}

local CHANCE = {
	sidestepleft = 0.1,
	sidestepright = 0.1
}

local CHECK_POS = {
	climb = true,
	vault = true,
	wallrunh = true,
	wallrunv = true
}

function CalcXPForNextLevel(level)
	return math.Round(0.25 * level ^ 3 + 0.8 * level ^ 2 + 2 * level)
end

-- XP is counted by the server if it's dedicated and by the client in singleplayer and P2P
if CLIENT and game.IsDedicated() or SERVER and not game.IsDedicated() then return end

hook.Add("OnParkour", "ParkourXP", function(event, ply)
	local reward = ParkourXP[event]

	if not reward or not IsValid(ply) or ply:IsBot() then return end
	if not ply:Alive() or ply:InVehicle() then return end

	ply.ParkourXPLast = ply.ParkourXPLast or {}

	local last = ply.ParkourXPLast[event]

	if not last then
		last = { time = 0 }

		ply.ParkourXPLast[event] = last
	end

	if CurTime() - last.time < 1 then return end

	last.time = CurTime()

	if math.random() >= (CHANCE[event] or 1) then return end

	if CHECK_POS[event] then
		local pos = ply:GetPos()

		if last.pos and last.pos:Distance(pos) <= 200 then return end

		last.pos = pos
	end

	ply:AddXP(reward * math.max(math.Round(ply:GetLevel() * 0.05), 1))
end)
