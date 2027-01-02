ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = "#beatrun.buildmode.spawn"
ENT.Author = ""
ENT.Category = "Beatrun"

ENT.Information = ""
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_OPAQUE

AddCSLuaFile()

ENT.Model = "models/editor/playerstart.mdl"

function ENT:Initialize()
	self:SetModel(self.Model)
	self:DrawShadow(false)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_NONE)
	self:SetCollisionBounds(Vector(-16, -16, 0), Vector(16, 16, 72))
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

function ENT:Draw()
	if BuildMode then self:DrawModel() end
end
