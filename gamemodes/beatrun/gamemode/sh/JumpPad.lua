-- Longer than the player needs to leave the pad, or a wall next to it would catch them before they fly up
local WALLRUN_DELAY = 0.25

local anywall = Vector(1000, 1000, 1000)
local skin = Vector(2, 2, 2)

local function IsBusy(ply)
	return ply:GetMoveType() ~= MOVETYPE_WALK or ply:GetClimbing() ~= 0 or ply:GetMantle() ~= 0 or ply:GetGrappling()
		or IsValid(ply:GetLadder()) or IsValid(ply:GetZipline()) or IsValid(ply:GetSwingbar()) or IsValid(ply:GetSwingpipe())
		or IsValid(ply:GetNW2Entity("Swingrope"))
end

-- The box covers the way until the next tick, so fast players don't fly through or land first
local function FindPad(ply, mv)
	local pads = ents.FindByClass("br_jumppad")
	if #pads == 0 then return end

	local origin, vel = mv:GetOrigin(), mv:GetVelocity()
	local step = vel * engine.TickInterval()
	local mins, maxs = ply:GetCollisionBounds()
	local center = origin + (mins + maxs) * 0.5

	mins, maxs = origin + mins - skin, origin + maxs + skin

	for i = 1, 3 do
		mins[i] = mins[i] + math.min(step[i], 0)
		maxs[i] = maxs[i] + math.max(step[i], 0)
	end

	for _, pad in ipairs(pads) do
		local pos, ang = pad:GetPos(), pad:GetAngles()
		local up = ang:Up()

		if (center - pos):Dot(up) > 0 and vel:Dot(up) < pad:GetPower() * 0.5 then
			if util.IsOBBIntersectingOBB(pos, ang, pad:OBBMins(), pad:OBBMaxs(), vector_origin, angle_zero, mins, maxs, 0) then return pad, up end
		end
	end
end

hook.Add("SetupMove", "JumpPad", function(ply, mv, cmd)
	if not ply:Alive() or IsBusy(ply) then return end

	local pad, up = FindPad(ply, mv)
	if not pad then return end

	-- These set the velocity themselves, so they end first and the push comes in the next tick
	if ply:GetSliding() or ply:GetWallrun() ~= 0 then
		ply:SetSlidingTime(0)
		ply:SetWallrunTime(0)

		return
	end

	local vel = mv:GetVelocity()

	mv:SetVelocity(vel + up * (pad:GetPower() - vel:Dot(up)))

	ply:SetGroundEntity(nil)
	ply:SetSafetyRollTime(0)

	ply:SetWallrunDir(anywall)
	ply:SetWallrunCount(0)
	ply:SetWallrunDelay(CurTime() + WALLRUN_DELAY)

	ParkourEvent("jump", ply)

	if IsFirstTimePredicted() then
		ply:EmitSound("Cloth.VaultSwish")
		ply:EmitSound("weapons/physcannon/superphys_launch1.wav", 60, 140, 0.15)
	end
end)
