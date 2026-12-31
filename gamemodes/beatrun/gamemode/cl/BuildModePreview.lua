BuildModeHidden = BuildModeHidden or {}
BuildModeLocked = BuildModeLocked or {}

local previews = {}
local models = {}
local dummies = {}

local function SetHidden(ent, hide)
	ent:SetNoDraw(hide)

	-- Ladders and balance beams draw with separate models
	if IsValid(ent.CLModel) then ent.CLModel:SetNoDraw(hide) end
	if IsValid(ent.CLModelEnd) then ent.CLModelEnd:SetNoDraw(hide) end

	local weapon = ent:IsNPC() and ent:GetActiveWeapon()
	if IsValid(weapon) then weapon:SetNoDraw(hide) end
end

-- The entity itself doesn't move until the server answers. With copy it also stays visible
function BuildModePreview(ent, pos, ang, endpos, copy)
	if not copy then
		if not previews[ent] then SetHidden(ent, true) end

		ent:SetRenderOrigin(pos)
		ent:SetRenderAngles(ang)
	end

	previews[ent] = { pos = pos, ang = ang, endpos = endpos }
end

function BuildModeStopPreview(ent)
	previews[ent] = nil

	if not IsValid(ent) then return end

	ent:SetRenderOrigin(nil)
	ent:SetRenderAngles(nil)

	SetHidden(ent, BuildMode and BuildModeHidden[ent] or false)
end

local function LaserEnd(pos, ang, laser)
	local filter = player.GetAll()
	filter[#filter + 1] = laser

	return util.QuickTrace(pos, ang:Up() * 100000, filter).HitPos
end

-- Course entities draw themselves at GetPos and GetEndPos, so they are moved only while drawing
local function DrawCourseEntity(ent, preview)
	local pos, ang = ent:GetPos(), ent:GetAngles()
	local shownend = ent:GetClass() == "br_laser" and LaserEnd(preview.pos, preview.ang, ent) or preview.endpos
	local endpos = shownend and ent:GetEndPos()

	ent:SetPos(preview.pos)
	ent:SetAngles(preview.ang)
	if endpos then ent:SetEndPos(shownend) end

	ent:SetupBones()
	ent:Draw()
	if ent.DrawCheckpoint then ent:DrawCheckpoint() end

	ent:SetPos(pos)
	ent:SetAngles(ang)
	if endpos then ent:SetEndPos(endpos) end
end

local function DrawModelPreview(ent, preview)
	local path = ent:GetModel()
	if not path then return end

	local model = models[path]

	if not IsValid(model) then
		model = ClientsideModel(path)
		if not IsValid(model) then return end

		model:SetNoDraw(true)
		models[path] = model
	end

	model:SetPos(preview.pos)
	model:SetAngles(preview.ang)
	model:SetMaterial(ent:GetMaterial())
	model:SetSkin(ent:GetSkin() or 0)
	model:SetSequence(ent:GetSequence())
	model:SetupBones()
	model:DrawModel()
end

hook.Add("PostDrawTranslucentRenderables", "BuildModePreview", function(depth, skybox, skybox3d)
	if depth or skybox or skybox3d then return end

	for ent, preview in pairs(previews) do
		if not IsValid(ent) then
			previews[ent] = nil
		elseif buildmode_ents[ent:GetClass()] then
			DrawCourseEntity(ent, preview)
		else
			DrawModelPreview(ent, preview)
		end
	end
end)

local function CreateDummy(class)
	local entity = scripted_ents.GetStored(class).t
	local dummy = ClientsideModel(entity.Model)
	if not IsValid(dummy) then return end

	dummy:SetNoDraw(true)
	dummy.Model = entity.Model
	dummy.ModelEnd = entity.ModelEnd
	dummy.offset = 0

	if class == "br_swingpipe" then dummy:SetMaterial("medge/redbrickvertex") end
	if class == "br_jumppad" then dummy:SetMaterial("medge/redplainplastervertex") end
	if class == "br_swingbar" then dummy:SetColor(Color(255, 0, 0)) end

	dummy.GetStartPos = function(self) return self:GetPos() end
	dummy.GetEndPos = function(self) return self.endpos end
	dummy.GetLadderHeight = function(self) return self.length - 75 end
	dummy.GetBalanceLength = function(self) return self.length end
	dummy.GetTall = function() return false end
	dummy.GetRing = function() return BuildModePlaceRing end
	dummy.GetCPNum = function() return table.Count(Checkpoints) + 1 end

	return dummy
end

-- The beam goes along Up, and Balance.lua expects Forward to look down
function BuildModeBalanceAngle(from, to)
	local ang = (to - from):Angle()
	ang.p = ang.p + 90
	ang:Normalize()

	return ang
end

-- Shows what will be placed, the positions are the same as in entplacefunc. pos is the second point if there is start.
-- The entity's own Draw runs on a dummy: a real entity would be found by LoadCheckpoints and by picking
function BuildModeDrawPlaced(class, pos, ang, start)
	if (class == "br_zipline" or class == "br_swingrope") and not start then return end

	local dummy = dummies[class]

	if not IsValid(dummy) then
		dummy = CreateDummy(class)
		if not dummy then return end

		dummies[class] = dummy
	end

	local origin = start or pos

	if class == "br_balance" then
		ang = start and BuildModeBalanceAngle(start, pos) or Angle(90, ang.y, 0)

		origin = origin - ang:Forward() * 10
		dummy.length = start and pos:Distance(origin) or 250
	elseif class == "br_ladder" then
		ang = Angle(0, ang.y, 0)
		dummy.length = start and pos:Distance(origin) or 125
	elseif class == "br_laser" then
		dummy.endpos = LaserEnd(origin, ang)
	else
		dummy.endpos = pos
	end

	dummy:SetPos(origin)
	dummy:SetAngles(ang)
	dummy:SetupBones()

	local entity = scripted_ents.GetStored(class).t

	-- Without its own light the dummy is black
	render.SuppressEngineLighting(true)
	render.ResetModelLighting(0.4, 0.4, 0.4)
	render.SetModelLighting(BOX_TOP, 1, 1, 1)
	render.SetModelLighting(BOX_FRONT, 0.7, 0.7, 0.7)

	entity.Draw(dummy)
	if entity.DrawCheckpoint then entity.DrawCheckpoint(dummy) end

	render.SuppressEngineLighting(false)

	-- Ladders and balance beams create these in Draw
	if IsValid(dummy.CLModel) then dummy.CLModel:SetNoDraw(true) end
	if IsValid(dummy.CLModelEnd) then dummy.CLModelEnd:SetNoDraw(true) end
end

function BuildModeSetHidden(ent, hide)
	BuildModeHidden[ent] = hide or nil
	if hide then buildmode_selected[ent] = nil end

	SetHidden(ent, hide)
end

function BuildModeSetLocked(ent, lock)
	BuildModeLocked[ent] = lock or nil
	if lock then buildmode_selected[ent] = nil end
end

function BuildModeForSelected(func)
	for _, ent in ipairs(table.GetKeys(buildmode_selected)) do
		if IsValid(ent) then func(ent, true) end
	end

	surface.PlaySound("buttonrollover.ogg")
end

function BuildModeShowAll()
	for ent, _ in pairs(BuildModeHidden) do
		if IsValid(ent) then SetHidden(ent, false) end
	end

	table.Empty(BuildModeHidden)
	table.Empty(BuildModeLocked)
end

local function ApplyHidden()
	for ent, _ in pairs(BuildModeHidden) do
		if IsValid(ent) then
			SetHidden(ent, BuildMode)
		else
			BuildModeHidden[ent] = nil
		end
	end

	for ent, _ in pairs(BuildModeLocked) do
		if not IsValid(ent) then BuildModeLocked[ent] = nil end
	end
end

-- An entity that comes back from far away becomes visible again
timer.Create("BuildModeHidden", 0.2, 0, function()
	if BuildMode then ApplyHidden() end
end)

-- Everything is visible while testing with P, but stays hidden after coming back
hook.Add("BuildModeState", "BuildModePreview", function(state, play)
	if not play then BuildModeShowAll() end

	ApplyHidden()

	if state then return end

	for ent, _ in pairs(previews) do BuildModeStopPreview(ent) end

	for path, model in pairs(models) do
		SafeRemoveEntity(model)

		models[path] = nil
	end

	for class, dummy in pairs(dummies) do
		SafeRemoveEntity(dummy.CLModel)
		SafeRemoveEntity(dummy.CLModelEnd)
		SafeRemoveEntity(dummy)

		dummies[class] = nil
	end
end)
