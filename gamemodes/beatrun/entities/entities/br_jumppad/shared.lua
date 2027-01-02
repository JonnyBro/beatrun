ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = "Jump pad"
ENT.Author = ""
ENT.Category = "Beatrun"

ENT.Information = ""
ENT.Spawnable = true
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

AddCSLuaFile()

ENT.Model = "models/hunter/blocks/cube150x150x025.mdl"
ENT.DefaultPower = 500

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "Power")
end

-- Not solid: sh/JumpPad.lua finds it by its box, and players don't get stuck on it or hurt by landing
function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetMaterial("medge/redplainplastervertex")
	self:DrawShadow(false)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_NONE)
	self:SetCollisionBounds(Vector(-35.6, -35.6, -6), Vector(35.6, 35.6, 6))

	if SERVER and self:GetPower() == 0 then self:SetPower(self.DefaultPower) end
end

local arrow = Material("medge/timetrial/checkpoint_arrow")
local arrowcolor = Color(255, 0, 0)

function ENT:Draw()
	self:DrawModel()

	local pos, up = self:GetPos(), self:GetAngles():Up()

	render.SetMaterial(arrow)

	for i = 0, 2 do
		local prog = (CurTime() * 0.75 + i / 3) % 1
		local from = pos + up * (8 + prog * 56)

		arrowcolor.a = 255 * (1 - prog)

		render.DrawBeam(from, from + up * 24, 32, 1, 0, arrowcolor)
	end
end

-- The only one the engine calls for this render group, the editor's preview calls Draw
function ENT:DrawTranslucent()
	self:Draw()
end
