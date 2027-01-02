ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = "Laser Hazard"
ENT.Author = ""
ENT.Category = "Beatrun"

ENT.Information = ""
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH

AddCSLuaFile()

ENT.Model = "models/maxofs2d/button_02.mdl"
ENT.NoClimbing = true
ENT.LaserLength = 100000

if CLIENT then
	language.Add("br_laser", "Laser Hazard")
end

function ENT:SetupDataTables()
	self:NetworkVar("Vector", 1, "EndPos")
end

-- Players and other lasers don't stop the beam, or they would protect everyone behind them
local function BeamFilter(ent)
	return not ent:IsPlayer() and ent:GetClass() ~= "br_laser"
end

function ENT:FindEnd()
	return util.QuickTrace(self:GetPos(), self:GetAngles():Up() * self.LaserLength, BeamFilter).HitPos
end

function ENT:Initialize()
	-- The client may not have the props yet, its own trace would go through them
	if SERVER then self:SetEndPos(self:FindEnd()) end

	self:SetModel(self.Model)

	local mins, maxs = Vector(0, -1, -1), Vector(0, 1, self:GetPos():Distance(self:GetEndPos()))

	if SERVER then
		self:PhysicsInitBox(mins, maxs)
		self:SetSolid(SOLID_VPHYSICS)
		self:GetPhysicsObject():EnableMotion(false)
	end

	self.NoPlayerCollisions = true

	if CLIENT then
		self:SetRenderBounds(mins, maxs)
		self:SetCollisionBounds(mins, maxs)
	end
end

function ENT:OnRemove()
end

function ENT:Think()
	if CLIENT then return end

	local pos, endpos = self:GetPos(), self:FindEnd()

	self:SetEndPos(endpos)

	for _, ply in ipairs(player.GetAll()) do
		if not ply:Alive() or ply.BuildMode or ply:InVehicle() or ply:HasGodMode() or cvars.Bool("sbox_godmode", false) then continue end

		if util.IntersectRayWithOBB(pos, endpos - pos, ply:GetPos(), angle_zero, ply:OBBMins(), ply:OBBMaxs()) then
			local dmginfo = DamageInfo()
				dmginfo:SetAttacker(self)
				dmginfo:SetInflictor(self)
				dmginfo:SetDamage(math.huge)
				dmginfo:SetDamageType(DMG_DISSOLVE)
			ply:TakeDamageInfo(dmginfo)

			ply:EmitSound("bigspark" .. math.random(1, 2) .. ".ogg")
		end
	end

	self:NextThink(CurTime())

	return true
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

local ropemat = Material("cable/physbeam")
local color_red = Color(255, 0, 0)

function ENT:Draw()
	local mins, maxs = self:GetCollisionBounds()

	self:SetRenderBounds(mins, maxs)
	self:DrawModel()
end

function ENT:DrawTranslucent()
	render.SetMaterial(ropemat)
	render.DrawBeam(self:GetPos(), self:GetEndPos(), 5, 0, 1, color_white)
end

function ENT:DrawLOC()
	local mins, maxs = self:GetCollisionBounds()

	self:SetRenderBounds(mins, maxs)

	render.SetMaterial(ropemat)
	render.DrawBeam(self:GetPos(), self:GetEndPos(), 5, 0, 1, color_red)
end