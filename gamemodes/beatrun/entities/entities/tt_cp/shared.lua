ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = "Checkpoint"
ENT.Author = ""
ENT.Category = "Beatrun"

ENT.Information = ""
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

AddCSLuaFile()

ENT.Model = "models/hunter/blocks/cube025x025x025.mdl"
ENT.IsFinish = false

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "CPNum")
	self:NetworkVar("Bool", 0, "Tall")
	self:NetworkVar("Bool", 1, "Ring")
end

local HEIGHT, TALL_HEIGHT = 150, 10000
local minb = Vector(-75, -75, 0)
local lowmaxb, tallmaxb = Vector(75, 75, HEIGHT), Vector(75, 75, TALL_HEIGHT)
local ringminb, ringmaxb = Vector(-75, -75, -24), Vector(75, 75, 24)
local rendermaxb = Vector(75, 75, 100)

function ENT:Initialize()
	self:SetModel(self.Model)
	self:DrawShadow(false)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_BBOX)
	self:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
	self:UpdateBounds()

	if CLIENT then
		self:SetRenderBounds(minb, rendermaxb)
		self.offset = 0
	else
		self:SetTrigger(true)
	end

	self:SetPos(self:GetPos() + Vector(-0, -0, 0))
end

function ENT:IsTilted()
	return self:GetAngles():Up().z < 0.999
end

-- A bounding box can't rotate, so around a tilted column it's bigger and Contains checks the rest
function ENT:UpdateBounds()
	local ang, tall, ring = self:GetAngles(), self:GetTall(), self:GetRing()
	if ang == self.boundsang and tall == self.boundstall and ring == self.boundsring then return end

	self.boundsang, self.boundstall, self.boundsring = ang, tall, ring
	self.shapemins = ring and ringminb or minb
	self.shapemaxs = ring and ringmaxb or tall and tallmaxb or lowmaxb
	self.tilted = self:IsTilted()

	if self.tilted then
		self:SetCollisionBounds(self:GetRotatedAABB(self.shapemins, self.shapemaxs))
	else
		self:SetCollisionBounds(self.shapemins, self.shapemaxs)
	end
end

function ENT:Contains(mins, maxs)
	local pos = self:GetPos()
	if not self.tilted then return util.IsBoxIntersectingBox(mins, maxs, pos + self.shapemins, pos + self.shapemaxs) end

	return util.IsOBBIntersectingOBB(pos, self:GetAngles(), self.shapemins, self.shapemaxs, vector_origin, angle_zero, mins, maxs, 0)
end

function ENT:GetStandPos()
	if self:GetRing() then return self:GetPos() - Vector(0, 0, 36) end

	local up = self:GetAngles():Up()

	return self:GetPos() + up * (up.z > 0.7 and 8 or up.z < -0.1 and 80 or 40)
end

local screencolor = Color(64, 0, 0, 64)

function ENT:Reached(ply)
	if Course_Name == "" and not ply.BuildModePlaying or ply.BuildMode or ply:GetNW2Int("CPNum", 1) ~= self:GetCPNum() then return end

	ply:SetNW2Int("CPNum", ply:GetNW2Int("CPNum", 1) + 1)

	if ply:GetNW2Int("CPNum", 1) > table.Count(Checkpoints) then
		FinishCourse(ply)
	else
		ply.CPSavePos = ply:GetPos()
		ply.CPSaveAng = ply:EyeAngles()
		ply.CPSaveVel = ply:GetVelocity()
		ply.CPSaveVehicle = nil

		local vehicle = ply:GetVehicle()

		if IsValid(vehicle) and not IsValid(vehicle:GetParent()) then
			ply.CPSaveVehicle = {
				ent = vehicle,
				id = BuildModeEntitySpawnable(vehicle) or (vehicle.VehicleName and "vehicle:" .. vehicle.VehicleName),
				pos = vehicle:GetPos(),
				ang = vehicle:GetAngles(),
				vel = vehicle:GetVelocity()
			}
		end

		ply:SaveParkourState()

		if not ply.BuildModePlaying then
			ply.CPHistory = ply.CPHistory or {}
			ply.CPHistory[self:GetCPNum()] = {
				pos = ply.CPSavePos,
				ang = ply.CPSaveAng,
				vel = ply.CPSaveVel,
				vehicle = ply.CPSaveVehicle,
				parkour = ply.ParkourSave
			}
		end

		net.Start("Checkpoint_Hit")
			net.WriteUInt(ply:GetNW2Int("CPNum", 1), 10)
		net.Send(ply)

		if game.IsDedicated() and not ply.BuildModePlaying and Beatrun_GetPractice(ply) == 0 then ply:AddXP(5) end
	end

	ply:ScreenFade(SCREENFADE.IN, screencolor, 0.25, 0)
end

function ENT:StartTouch(ent)
	if ent:IsPlayer() and not self.tilted then self:Reached(ent) end
end

function ENT:Touch(ent)
	if self.tilted and ent:IsPlayer() and self:Contains(ent:WorldSpaceAABB()) then self:Reached(ent) end
end

-- Players in vehicles are parented to them and never touch triggers
function ENT:Think()
	self:UpdateBounds()

	if CLIENT then return end

	for _, ply in player.Iterator() do
		if not ply:InVehicle() or ply:GetNW2Int("CPNum", 1) ~= self:GetCPNum() then continue end

		local vehicle = ply:GetVehicle()
		local root = IsValid(vehicle:GetParent()) and vehicle:GetParent() or vehicle

		if self:Contains(root:WorldSpaceAABB()) then self:Reached(ply) end
	end

	self:NextThink(CurTime() + 0.05)

	return true
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

function ENT:Use(activator, caller, usetype)
end

function ENT:OnRemove()
end

local radius = 75
local red = Color(255, 0, 0, 200)
local RING_SEGMENTS = 32
local circlepos = Vector()

local checkheight = 64 -- eyepos diff
local arrow = Material("medge/timetrial/checkpoint_arrow")
local asize = 32

function ENT:DrawCheckpoint()
	if not BuildMode and CheckpointNumber ~= self:GetCPNum() then return end

	render.SetColorMaterial()

	red.a = math.Clamp(LocalPlayer():GetPos():Distance(self:GetPos()) * 0.2, 25, 200)

	local ang = self:GetAngles()
	local up = ang:Up()
	local ring = self:GetRing()
	local column = up * (self:GetTall() and TALL_HEIGHT or HEIGHT)
	local last

	for i = 0, ring and RING_SEGMENTS or -1 do
		local angle = i * math.pi * 2 / RING_SEGMENTS

		circlepos:SetUnpacked(math.cos(angle) * radius, math.sin(angle) * radius, 0)
		circlepos:Rotate(ang)

		local point = self:GetPos() + circlepos
		if last then render.DrawBeam(last, point, 8, 0, 1, red, true) end

		last = point
	end

	for i = 0, ring and -1 or 16 do
		local angle = i * math.pi * 2 / 16 + self.offset

		circlepos:SetUnpacked(math.cos(angle) * radius, math.sin(angle) * radius, 0)
		circlepos:Rotate(ang)

		local newpos = self:GetPos() + circlepos

		render.DrawBeam(newpos, newpos + column, 8, 0, 1, red, true)
	end

	local nextCP = IsValid(Checkpoints[self:GetCPNum() + 1]) and Checkpoints[self:GetCPNum() + 1] or self

	local selfpos = self:GetPos() + up * (ring and 0 or checkheight)
	local fwAng = (nextCP:GetPos() - selfpos):GetNormalized():Angle()

	for i = 0, 1, 0.1 do
		local prog = (SysTime() * .25) % 0.1 + i

		red.a = 255 * (prog > 0.5 and 0.5 - prog or prog) * 2

		local size = asize * (1 - prog)
		local pos = selfpos - fwAng:Forward() * asize + fwAng:Forward() * (asize * 2) * prog

		render.SetMaterial(arrow)
		render.DrawBeam(pos - fwAng:Forward() * size * .5, pos + fwAng:Forward() * size * .5, size, 1, 0, red)
	end

	self.offset = self.offset + 0.00075

	if self.offset >= 180 then
		self.offset = 0
	end
end

function ENT:Draw()
end

-- Not in DrawTranslucent: with bounds as tall as the column the engine also draws it in the 3D skybox
if CLIENT then
	hook.Add("PostDrawTranslucentRenderables", "BeatrunCheckpoints", function(depth, skybox, skybox3d)
		if depth or skybox or skybox3d then return end

		for _, cp in ipairs(ents.FindByClass("tt_cp")) do
			if not cp:GetNoDraw() then cp:DrawCheckpoint() end
		end
	end)
end

local circlesprite = Material("circle.png", "nocull")

function ENT:DrawLOC()
	if not BuildMode and CheckpointNumber ~= self:GetCPNum() then return end

	render.SetMaterial(circlesprite)

	red.a = math.Clamp(LocalPlayer():GetPos():Distance(self:GetPos()) * 0.2, 25, 200)

	local f = LocalPlayer():EyeAngles():Forward()

	for i = 0, 16 do
		local angle = i * math.pi * 2 / 16 + self.offset

		circlepos:SetUnpacked(math.cos(angle) * radius, math.sin(angle) * radius, 0)
		circlepos:Rotate(self:GetAngles())

		local newpos = self:GetPos() + circlepos

		render.DrawQuadEasy(newpos, f, 6, 6, red)
	end

	self.offset = self.offset + 0.00075

	if self.offset >= 180 then
		self.offset = 0
	end
end
