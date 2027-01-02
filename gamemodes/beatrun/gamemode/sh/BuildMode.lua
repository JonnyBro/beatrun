buildmode_props = {}
buildmode_propmatsblacklist = {}

local blocksdir = "models/hunter/blocks/"
local blocksdir_s = blocksdir .. "*.mdl"

for _, v in ipairs(file.Find(blocksdir_s, "GAME")) do
	table.insert(buildmode_props, blocksdir .. v:lower())
end

local blocksdir = "models/hunter/triangles/"
local blocksdir_s = blocksdir .. "*.mdl"

for _, v in ipairs(file.Find(blocksdir_s, "GAME")) do
	table.insert(buildmode_props, blocksdir .. v:lower())
end

local blocksdir = "models/props_phx/construct/glass/"
local blocksdir_s = blocksdir .. "*.mdl"

for _, v in ipairs(file.Find(blocksdir_s, "GAME")) do
	local key = table.insert(buildmode_props, blocksdir .. v:lower())
	buildmode_propmatsblacklist[key] = true
end

buildmode_entmodels = {
	br_spawn = "models/editor/playerstart.mdl",
	br_swingpipe = "models/parkoursource/pipe_standard.mdl",
	br_ladder = "models/maxofs2d/lamp_projector.mdl",
	br_balance = "models/maxofs2d/lamp_projector.mdl",
	br_mat = "models/crashpad.mdl",
	br_swingrope = "models/hunter/blocks/cube025x025x025.mdl",
	br_laser = "models/maxofs2d/button_02.mdl",
	br_zipline = "models/hunter/blocks/cube025x025x025.mdl",
	tt_cp = "models/props_phx/construct/windows/window_angle360.mdl",
	br_swingbar = "models/hunter/plates/plate2.mdl",
	br_hookpoint = "models/Roller.mdl",
	br_jumppad = "models/hunter/blocks/cube150x150x025.mdl"
}

local misc = { "models/hunter/misc/lift2x2.mdl", "models/hunter/misc/stair1x1.mdl", "models/hunter/misc/stair1x1inside.mdl", "models/hunter/misc/stair1x1outside.mdl", "models/props_combine/combine_barricade_short02a.mdl", "models/props_combine/combine_bridge_b.mdl", "models/props_docks/channelmarker_gib02.mdl", "models/props_docks/channelmarker_gib04.mdl", "models/props_docks/channelmarker_gib03.mdl", "models/props_lab/blastdoor001a.mdl", "models/props_lab/blastdoor001c.mdl", "models/props_wasteland/cargo_container01.mdl", "models/props_wasteland/cargo_container01b.mdl", "models/props_wasteland/cargo_container01c.mdl", "models/props_wasteland/horizontalcoolingtank04.mdl", "models/props_wasteland/laundry_washer001a.mdl", "models/props_wasteland/laundry_washer003.mdl", "models/props_junk/TrashDumpster01a.mdl", "models/props_junk/TrashDumpster02.mdl", "models/props_junk/wood_crate001a.mdl", "models/props_junk/wood_crate002a.mdl", "models/props_junk/wood_pallet001a.mdl", "models/props_c17/fence01a.mdl", "models/props_c17/fence01b.mdl", "models/props_c17/fence02a.mdl", "models/props_c17/fence03a.mdl", "models/props_c17/fence04a.mdl", "models/props_wasteland/interior_fence001g.mdl", "models/props_wasteland/interior_fence002d.mdl", "models/props_wasteland/interior_fence002e.mdl", "models/props_building_details/Storefront_Template001a_Bars.mdl", "models/props_wasteland/wood_fence01a.mdl", "models/props_wasteland/wood_fence02a.mdl", "models/props_c17/concrete_barrier001a.mdl", "models/props_wasteland/medbridge_base01.mdl", "models/props_wasteland/medbridge_post01.mdl", "models/props_wasteland/medbridge_strut01.mdl", "models/props_c17/column02a.mdl", "models/props_junk/iBeam01a_cluster01.mdl", "models/props_junk/iBeam01a.mdl", "models/props_canal/canal_cap001.mdl", "models/props_canal/canal_bridge04.mdl", "models/Mechanics/gears2/pinion_80t3.mdl", "models/props_phx/gears/rack36.mdl", "models/props_phx/gears/rack70.mdl", "models/cranes/crane_frame.mdl", "models/cranes/crane_docks.mdl", "models/props_wasteland/cranemagnet01a.mdl" }

for _, v in ipairs(misc) do
	local key = table.insert(buildmode_props, v:lower())
	buildmode_propmatsblacklist[key] = true
end

misc = nil

buildmode_ents = {
	br_spawn = true,
	br_swingpipe = true,
	br_swingrope = true,
	br_ladder = true,
	br_balance = true,
	br_mat = true,
	br_laser = true,
	br_zipline = true,
	tt_cp = true,
	br_swingbar = true,
	br_hookpoint = true,
	br_jumppad = true
}

entplacefunc_prespawn = {
	br_zipline = true,
	br_swingrope = true
}

entplacefunc = {
	br_ladder = function(self, vecextra)
		self:SetPos(self:GetPos() + self:GetAngles():Forward() * 10)
		vecextra:Set(vecextra + self:GetAngles():Forward() * 10)
		self:LadderHeightExact(vecextra:Distance(self:GetPos()) - 75)
	end,
	br_balance = function(self, vecextra)
		self:BalanceLengthExact(vecextra:Distance(self:GetPos()))
	end,
	br_zipline = function(self, vecextra, vec)
		self:SetPos(vec)
		self:SetStartPos(vec)
		self:SetEndPos(vecextra)
		self:SetTwoWay(net.ReadBool())
	end,
	br_swingrope = function(self, vecextra, vec)
		self:SetPos(vec)
		self:SetStartPos(vec)
		self:SetEndPos(vecextra)
	end
}

buildmode_props_index = {}

for k, v in pairs(buildmode_props) do
	buildmode_props_index[v] = k
end

function BuildModeCustomPropMat(prop)
	local index = buildmode_props_index[string.lower(prop:GetModel() or "")]
	if index and buildmode_propmatsblacklist[index] and not prop.hr then return end

	if prop.hr then
		prop:SetMaterial("medge/redplainplastervertex")
	elseif index and not buildmode_propmatsblacklist[index] then
		prop:SetMaterial("medge/plainplastervertex")
	else
		prop:SetMaterial("")
	end
end

-- The preview on the client and the move on the server
function BuildModeTransform(pos, ang, pivot, axis, deg, delta)
	if deg ~= 0 then
		local rotation = Angle()
		rotation:RotateAroundAxis(axis, deg)

		local offset = pos - pivot
		offset:Rotate(rotation)

		pos = pivot + offset
		ang = Angle(ang)
		ang:RotateAroundAxis(axis, deg)
	end

	return pos + delta, ang
end

function BuildModeIsCustomModel(index)
	return isstring(index) and string.StartWith(index, "models/")
end

function BuildModeSpawnable(id)
	if not isstring(id) then return end

	local kind, name = string.match(id, "^(%a+):(.+)$")
	local data

	if kind == "vehicle" then
		data = list.GetForEdit("Vehicles")[name]
	elseif kind == "npc" then
		data = list.GetForEdit("NPC")[name]
	end

	if data then return kind, name, data end
end

function BuildModeEntitySpawnable(ent)
	local id = ent:GetNW2String("BRSpawnable")

	return id ~= "" and id or nil
end

function BuildModeSpawnableModel(data)
	local model = istable(data.Model) and data.Model[1] or data.Model

	return isstring(model) and model or "models/editor/playerstart.mdl"
end

function BuildModeItemModel(index)
	if BuildModeIsCustomModel(index) then return index end

	local kind, _, data = BuildModeSpawnable(index)
	if kind then return BuildModeSpawnableModel(data) end

	return buildmode_props[index] or buildmode_entmodels[index]
end

function BuildModeIsValidModelPath(model)
	return isstring(model) and string.StartWith(model, "models/") and string.EndsWith(model, ".mdl") and not string.find(model, "..", 1, true) and util.IsValidModel(model)
end

Course_StartPos = Course_StartPos or Vector()
Course_StartAng = Course_StartAng or 0

-- The format has no flag for it: zeros mean that players start at the spawns of the map
function BuildModeHasSpawn() return Course_StartPos ~= vector_origin end

function BuildModeFindSpawn() return ents.FindByClass("br_spawn")[1] end
