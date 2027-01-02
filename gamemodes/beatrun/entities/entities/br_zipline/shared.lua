ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = "Zipline"
ENT.Author = ""
ENT.Category = "Beatrun"

ENT.Information = ""
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_OPAQUE

AddCSLuaFile()

ENT.Model = "models/parkoursource/pipe_standard.mdl"
ENT.NoClimbing = true

function ENT:SetupDataTables()
	self:NetworkVar("Vector", 0, "StartPos")
	self:NetworkVar("Vector", 1, "EndPos")
	self:NetworkVar("Bool", 0, "TwoWay")
end

function ENT:Initialize()
	self:SetPos(self:GetStartPos())
	self:SetModel(self.Model)

	local ang = (self:GetEndPos() - self:GetStartPos()):Angle()
	local mins, maxs = Vector(-8, -8, 0), Vector(self:GetStartPos():Distance(self:GetEndPos()), 0, 8)

	self:SetAngles(ang)
	self:PhysicsInitBox(mins, maxs)
	self:SetSolid(SOLID_VPHYSICS)
	self.NoPlayerCollisions = true
	self:EnableCustomCollisions(true)
	self:GetPhysicsObject():EnableMotion(false)

	if CLIENT then
		self:SetRenderBounds(mins, maxs)
	end
end

function ENT:OnRemove()
end

function ENT:Think()
	-- The length check is for the client, both points can change there at once
	if self:GetPos() ~= self:GetStartPos() or self.BoxLength ~= self:GetStartPos():Distance(self:GetEndPos()) then
		self:SetStartPos(self:GetPos())
		self.BoxLength = self:GetStartPos():Distance(self:GetEndPos())

		local ang = (self:GetEndPos() - self:GetStartPos()):Angle()
		local mins, maxs = Vector(-8, -8, 0), Vector(self:GetStartPos():Distance(self:GetEndPos()), 0, 8)

		self:SetAngles(ang)

		if CLIENT then
			self:SetRenderAngles(ang)
		end

		self:PhysicsInitBox(mins, maxs)
		self:SetSolid(SOLID_VPHYSICS)
		self.NoPlayerCollisions = true
		self:EnableCustomCollisions(true)
		self:GetPhysicsObject():EnableMotion(false)
	end

	self:NextThink(CurTime() + 5)

	return true
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

local ropemat = Material("cable/cable2")
local color_red = Color(255, 0, 0)

function ENT:Draw()
	local mins, maxs = self:GetCollisionBounds()

	self:SetRenderBounds(mins, maxs)

	render.SetMaterial(ropemat)
	render.DrawBeam(self:GetPos(), self:GetEndPos(), 5, 0, 1, color_white)
end

function ENT:DrawLOC()
	local mins, maxs = self:GetCollisionBounds()

	self:SetRenderBounds(mins, maxs)

	render.SetMaterial(ropemat)
	render.DrawBeam(self:GetPos(), self:GetEndPos(), 5, 0, 1, color_red)
end