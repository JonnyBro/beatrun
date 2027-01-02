CreateConVar("Beatrun_Totsugeki", 1, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "", 0, 1)
CreateConVar("Beatrun_TotsugekiSpam", 0, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "", 0, 1)
CreateConVar("Beatrun_TotsugekiHeading", 0, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "", 0, 1)
CreateConVar("Beatrun_TotsugekiDir", 0, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "", 0, 1)
local totsugekiaudio = CreateConVar("Beatrun_TotsugekiAudio", 1, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "", 0, 1)

local function Dive(ply, mv, cmd)
	-- Falling on the back ends a dive (a turn in a long flight, a hit by an antlion guard), with both the player can't get up
	if ply:GetJumpTurn() and ply:GetDive() then
		ply:SetDive(false)
		ply:SetCrouchJumpTime(0)
	end

	if not ply:GetJumpTurn() and (not ply:GetDive() or ply:GetDive() and ply.QuakeJumping and Beatrun_GetRule("totsugeki") and Beatrun_GetRule("totsugekiSpam")) and ply:GetCrouchJump() and mv:KeyPressed(IN_ATTACK2) then
		local vel = mv:GetVelocity()
		local vel2 = Vector(vel)
		vel2.z = 0

		local vel2len = vel2:Length()
		local ang = cmd:GetViewAngles()
		ang.x = 0

		local velmul = 15 / (math.max(vel2len - 100, 40) * 0.003)

		vel:Add(ang:Forward() * velmul)
		vel:Add(Vector(0, 0, 70))

		mv:SetVelocity(vel)

		ply:SetCrouchJumpTime(CurTime() + 1.65)
		ply:SetDive(true)

		ply:ViewPunch(Angle(-10, 0, 0))

		ParkourEvent("divestart", ply)

		if ply:UsingRH() and ply:GetActiveWeapon():GetQuakeJumping() and Beatrun_GetRule("totsugeki") then
			if SERVER then
				if totsugekiaudio:GetBool() then
					ply:EmitSound("misc/totsugeki" .. math.random(1, 2) .. ".mp3", 60, 100, 1, CHAN_VOICE)
				end

				local vPoint = mv:GetOrigin()
				local effectdata = EffectData()

				effectdata:SetOrigin(vPoint)

				util.Effect("WaterSurfaceExplosion", effectdata)
			elseif CLIENT and IsFirstTimePredicted() then
				local vPoint = mv:GetOrigin()
				local effectdata = EffectData()

				effectdata:SetOrigin(vPoint)

				util.Effect("WaterSurfaceExplosion", effectdata)
			end

			local ang = cmd:GetViewAngles()

			if not Beatrun_GetRule("totsugekiHeading") then
				ang.x = 0
			end

			vel:Set(ang:Forward() * 800)

			if not Beatrun_GetRule("totsugekiDir") then
				vel:Set(vel2)
				vel:Add(ang:Forward() * 200)
			end

			vel:Add(Vector(0, 0, 70))
			mv:SetVelocity(vel)
		end
	end

	mv:AddKey(IN_BULLRUSH)

	if ply:GetDive() then
		if ply:GetMoveType() == MOVETYPE_NOCLIP or ply:WaterLevel() >= 3 or not ply:Alive() then
			ply:SetDive(false)
			ply:SetCrouchJump(false)
			ply:SetDiveSliding(false)

			ParkourEvent("diveslideend", ply)

			return
		end

		if not cmd:KeyDown(IN_DUCK) then
			mv:AddKey(IN_BULLRUSH)
		end

		mv:AddKey(IN_DUCK)

		if ply:OnGround() and mv:KeyDown(IN_BULLRUSH) and ply:GetSafetyRollKeyTime() > CurTime() then
			mv:SetButtons(0)
		end
	end
end

hook.Add("SetupMove", "Dive", Dive)
