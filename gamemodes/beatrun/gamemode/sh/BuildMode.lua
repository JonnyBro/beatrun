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
	br_hookpoint = "models/Roller.mdl"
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
	br_hookpoint = true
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

-- After a drag StartPos catches up with GetPos only in Think, on the server it can take 5 seconds
entsavefunc = {
	br_zipline = function(self, tbl)
		tbl.StartPos = self:GetPos()
		tbl.EndPos = self:GetEndPos()
		tbl.TwoWay = self:GetTwoWay()
	end,
	br_ladder = function(self, tbl)
		tbl.LadderHeight = self:GetLadderHeight()
	end,
	br_balance = function(self, tbl)
		tbl.BalanceLength = self:GetBalanceLength()
	end,
	br_swingrope = function(self, tbl)
		tbl.StartPos = self:GetPos()
		tbl.EndPos = self:GetEndPos()
	end
}

entreadfunc = {
	br_zipline = function(self, tbl)
		self:SetPos(tbl.StartPos)
		self:SetStartPos(tbl.StartPos)
		self:SetEndPos(tbl.EndPos)
		self:SetTwoWay(tbl.TwoWay or false)

		return true
	end,
	br_ladder = function(self, tbl)
		timer.Simple(0, function()
			if IsValid(self) and self.LadderHeightExact then
				self:LadderHeightExact(tbl.LadderHeight)
			end
		end)

		self:SetPos(tbl.pos + tbl.ang:Forward() * 10)
		self:SetAngles(tbl.ang)

		return true
	end,
	br_balance = function(self, tbl)
		timer.Simple(0, function()
			if IsValid(self) and self.BalanceLengthExact then
				self:BalanceLengthExact(tbl.BalanceLength)
			end
		end)

		self:SetPos(tbl.pos + tbl.ang:Forward() * 10)
		self:SetAngles(tbl.ang)

		return true
	end,
	br_swingrope = function(self, tbl)
		self:SetPos(tbl.StartPos)
		self:SetStartPos(tbl.StartPos)
		self:SetEndPos(tbl.EndPos)

		return true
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

COURSE_MAX_SIZE = 16 * 1024 * 1024
local COURSE_MAX_ELEMENTS = 4096
local COURSE_MAX_CHECKPOINTS = 512
local COURSE_MAX_SPAWNABLES = 256
local COURSE_MAX_COORD = 65536
-- A net message can't be bigger than 64 KB, so courses are sent in parts
local COURSE_CHUNK_SIZE = 32000
local COURSE_MAX_CHUNKS = 64

local function IsCourseCoords(v)
	for i = 1, 3 do
		local c = v[i]
		if c ~= c or math.abs(c) > COURSE_MAX_COORD then return false end
	end

	return true
end

local function IsCoursePos(v)
	return isvector(v) and IsCourseCoords(v)
end

local function IsCourseAng(v)
	return isangle(v) and IsCourseCoords(v)
end

-- NaN fails both comparisons. Ladders are saved 75 units shorter, so short ones are negative
local function IsCourseLength(v)
	return isnumber(v) and v > -75 and v <= COURSE_MAX_COORD
end

local function CourseList(v, max, what)
	if v == nil then return {} end
	if not istable(v) then return nil, what .. " is not a list" end
	if #v > max then return nil, string.format("too many %s (%d, max %d)", what, #v, max) end

	return v
end

local function ValidateCourseProp(v)
	if not istable(v) or not IsCoursePos(v.pos) or not IsCourseAng(v.ang) then return end

	local model = v.model

	if tonumber(model) then
		model = buildmode_props[tonumber(model)]
	elseif isstring(model) then
		model = string.lower(model)

		if not buildmode_props_index[model] and not BuildModeIsValidModelPath(model) then return end
	else
		return
	end

	if not model then return end

	return { model = model, pos = v.pos, ang = v.ang, hr = v.hr == true }
end

-- Fields the entreadfunc of each class relies on, on top of pos and ang
local courseentfields = {
	br_zipline = { StartPos = IsCoursePos, EndPos = IsCoursePos },
	br_swingrope = { StartPos = IsCoursePos, EndPos = IsCoursePos },
	br_ladder = { LadderHeight = IsCourseLength },
	br_balance = { BalanceLength = IsCourseLength }
}

local function ValidateCourseEntity(v)
	if not istable(v) or not isstring(v.ent) or not buildmode_ents[v.ent] then return end
	if not IsCoursePos(v.pos) or not IsCourseAng(v.ang) then return end

	local ent = { ent = v.ent, pos = v.pos, ang = v.ang, TwoWay = v.TwoWay == true }

	for field, check in pairs(courseentfields[v.ent] or {}) do
		if not check(v[field]) then return end

		ent[field] = v[field]
	end

	return ent
end

local function ValidateCourseSpawnable(v)
	if not istable(v) or not BuildModeSpawnable(v.id) then return end
	if not IsCoursePos(v.pos) or not IsCourseAng(v.ang) then return end

	local weapon = v.weapon
	if weapon ~= nil and not (isstring(weapon) and string.match(weapon, "^[%w_]*$")) then weapon = nil end

	return { id = v.id, pos = v.pos, ang = v.ang, weapon = weapon, noai = v.noai == true }
end

local function ValidateCourseList(src, validate, course)
	local out = {}

	for _, v in ipairs(src) do
		local valid = validate(v)

		if valid then
			table.insert(out, valid)
		else
			course.dropped = course.dropped + 1
		end
	end

	return out
end

-- Courses come from other players through the database, so nothing in them is trusted:
-- everything is checked before the map is cleaned up, unknown elements are dropped
function Beatrun_ValidateCourse(courseData)
	if not istable(courseData) then return nil, "not a course" end

	local props, err = CourseList(courseData[1], COURSE_MAX_ELEMENTS, "props")
	if not props then return nil, err end

	local cps
	cps, err = CourseList(courseData[2], COURSE_MAX_CHECKPOINTS, "checkpoints")
	if not cps then return nil, err end

	local entities
	entities, err = CourseList(courseData[6], COURSE_MAX_ELEMENTS, "entities")
	if not entities then return nil, err end

	local spawnables
	spawnables, err = CourseList(courseData[8], COURSE_MAX_SPAWNABLES, "spawnables")
	if not spawnables then return nil, err end

	if #props + #entities + #spawnables > COURSE_MAX_ELEMENTS then return nil, "too many elements" end
	if not IsCoursePos(courseData[3]) then return nil, "invalid start position" end

	for _, v in ipairs(cps) do
		if not IsCoursePos(v) then return nil, "invalid checkpoint" end
	end

	local ang = tonumber(courseData[4])
	if not ang or ang ~= ang then ang = 0 end

	-- 0 means no speed limit. It is sent as an 11 bit net int, so it has to be a plain number
	local speed = tonumber(courseData[7]) or 325
	if speed ~= speed then speed = 325 end
	speed = speed > 0 and math.Clamp(math.floor(speed), 325, 1000) or 0

	local course = {
		pos = courseData[3],
		ang = math.NormalizeAngle(ang),
		name = isstring(courseData[5]) and string.sub(courseData[5], 1, 128) or "",
		speed = speed,
		cps = cps,
		dropped = 0
	}

	course.props = ValidateCourseList(props, ValidateCourseProp, course)
	course.entities = ValidateCourseList(entities, ValidateCourseEntity, course)
	course.spawnables = ValidateCourseList(spawnables, ValidateCourseSpawnable, course)

	return course
end

local COURSE_MAX_DEPTH = 8

-- Big courses don't fit into the default limits of JSONToTable. Without them the nesting is checked here,
-- comments and single quotes could hide it and are never in a real course
function Beatrun_ParseCourse(json)
	if not isstring(json) then return end

	local bare = string.gsub(json, "\\.", "")
	bare = string.gsub(bare, "\"[^\"]*\"", "")
	if string.find(bare, "[/']") then return end

	local depth = 0

	for bracket in string.gmatch(bare, "[%[%]{}]") do
		depth = depth + ((bracket == "[" or bracket == "{") and 1 or -1)
		if depth > COURSE_MAX_DEPTH then return end
	end

	return util.JSONToTable(json, true)
end

-- A course file as it's saved on disk or sent by the database: LZMA or plain JSON
function Beatrun_CheckCourseData(data)
	if not isstring(data) then return nil, "no data" end

	local json = util.Decompress(data, COURSE_MAX_SIZE) or data

	return Beatrun_ValidateCourse(Beatrun_ParseCourse(json))
end

-- Sends to the server if there is no ply
function Beatrun_SendCourseChunks(message, data, ply)
	local count = math.ceil(#data / COURSE_CHUNK_SIZE)
	local index = 0
	local timername = "BeatrunSendCourse" .. message .. (ply and ply:EntIndex() or "")

	local function SendChunk()
		if ply and not IsValid(ply) then return timer.Remove(timername) end

		index = index + 1

		local chunk = string.sub(data, (index - 1) * COURSE_CHUNK_SIZE + 1, index * COURSE_CHUNK_SIZE)

		net.Start(message)
			net.WriteUInt(index, 8)
			net.WriteUInt(count, 8)
			net.WriteUInt(#chunk, 16)
			net.WriteData(chunk, #chunk)
		if ply then net.Send(ply) else net.SendToServer() end

		if CLIENT and index == count then LoadCheckpoints() end
	end

	-- Replaces the timer of a course that is still being sent
	timer.Remove(timername)
	SendChunk()

	if count > 1 then timer.Create(timername, 0.1, count - 1, SendChunk) end
end

-- Keeps the parts in holder.CourseChunks, returns the whole data after the last one
function Beatrun_ReadCourseChunk(holder)
	local index = net.ReadUInt(8)
	local count = net.ReadUInt(8)
	local size = net.ReadUInt(16)

	if index == 1 then holder.CourseChunks = {} end

	local chunks = holder.CourseChunks

	if not chunks or index ~= #chunks + 1 or index > count or count > COURSE_MAX_CHUNKS or size > COURSE_CHUNK_SIZE then
		holder.CourseChunks = nil

		return print("[BR] Error while receiving a course")
	end

	chunks[index] = net.ReadData(size)

	if index < count then return end

	holder.CourseChunks = nil

	return table.concat(chunks)
end
