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
	end,
	br_jumppad = function(self, tbl)
		tbl.Power = self:GetPower()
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
	end,
	br_jumppad = function(self, tbl)
		self:SetPower(tbl.Power)
	end
}

JUMPPAD_MIN_POWER, JUMPPAD_MAX_POWER = 100, 3000

COURSE_MAX_SIZE = 16 * 1024 * 1024
local COURSE_MAX_ELEMENTS = 4096
local COURSE_MAX_CHECKPOINTS = 512
local COURSE_MAX_SPAWNABLES = 256
local COURSE_MAX_COORD = 65536
local COURSE_MAX_ADDONS = 50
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

local function IsCoursePower(v)
	return isnumber(v) and v >= JUMPPAD_MIN_POWER and v <= JUMPPAD_MAX_POWER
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
	br_balance = { BalanceLength = IsCourseLength },
	br_jumppad = { Power = IsCoursePower }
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

-- Old courses have only positions, their checkpoints are vertical and as tall as they always were
local function ValidateCourseCheckpoint(v)
	if IsCoursePos(v) then return { pos = v, ang = Angle(), tall = true } end
	if not istable(v) or not IsCoursePos(v.pos) or v.ang ~= nil and not IsCourseAng(v.ang) then return end

	return { pos = v.pos, ang = v.ang or Angle(), tall = v.tall == true, ring = v.ring == true }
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

-- Course_ID is the CRC of the string inside only, so times and records survive a new name.
-- An old course goes inside as it is and keeps its ID too
local COURSE_VERSION = 2

function Beatrun_EncodeCourse(course, inner)
	inner = inner or util.TableToJSON({
		props = course.props,
		cps = course.cps,
		pos = course.pos,
		ang = course.ang,
		entities = course.entities,
		speed = course.speed,
		spawnables = course.spawnables,
		rules = course.rules
	})

	return util.TableToJSON({
		version = COURSE_VERSION,
		name = course.name,
		map = course.map,
		mapversion = course.mapversion,
		authortime = course.authortime,
		addons = course.addons and #course.addons > 0 and course.addons or nil,
		course = inner
	})
end

-- The first version of the format is an array. speed is 0 without a limit, spawnables are vehicles and NPCs
function Beatrun_UnpackCourse(data)
	if not istable(data) then return end

	return {
		props = data[1],
		cps = data[2],
		pos = data[3],
		ang = data[4],
		name = data[5],
		entities = data[6],
		speed = data[7],
		spawnables = data[8]
	}
end

-- Workshop ids, they are too big for numbers
function Beatrun_ValidateAddons(raw)
	local out, seen = {}, {}
	if not istable(raw) then return out end

	for _, id in ipairs(raw) do
		if #out >= COURSE_MAX_ADDONS then break end

		if isstring(id) and #id <= 20 and string.match(id, "^%d+$") and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end

	return out
end

-- Courses come from other players through the database, so nothing in them is trusted:
-- everything is checked before the map is cleaned up, unknown elements are dropped
function Beatrun_ValidateCourse(raw)
	if not istable(raw) then return nil, "not a course" end

	local props, err = CourseList(raw.props, COURSE_MAX_ELEMENTS, "props")
	if not props then return nil, err end

	local cps
	cps, err = CourseList(raw.cps, COURSE_MAX_CHECKPOINTS, "checkpoints")
	if not cps then return nil, err end

	local entities
	entities, err = CourseList(raw.entities, COURSE_MAX_ELEMENTS, "entities")
	if not entities then return nil, err end

	local spawnables
	spawnables, err = CourseList(raw.spawnables, COURSE_MAX_SPAWNABLES, "spawnables")
	if not spawnables then return nil, err end

	if #props + #entities + #spawnables > COURSE_MAX_ELEMENTS then return nil, "too many elements" end
	if not IsCoursePos(raw.pos) then return nil, "invalid start position" end

	local checkpoints = {}

	for i, v in ipairs(cps) do
		checkpoints[i] = ValidateCourseCheckpoint(v)
		if not checkpoints[i] then return nil, "invalid checkpoint" end
	end

	local ang = tonumber(raw.ang)
	if not ang or ang ~= ang then ang = 0 end

	-- 0 means no speed limit. It is sent as an 11 bit net int, so it has to be a plain number
	local speed = tonumber(raw.speed) or 325
	if speed ~= speed then speed = 325 end
	speed = speed > 0 and math.Clamp(math.floor(speed), 325, 1000) or 0

	local course = {
		version = raw.version,
		map = isstring(raw.map) and raw.map ~= "" and #raw.map <= 64 and raw.map or nil,
		mapversion = isnumber(raw.mapversion) and raw.mapversion or nil,
		authortime = isnumber(raw.authortime) and raw.authortime > 0 and raw.authortime <= 86400 and raw.authortime or nil,
		addons = Beatrun_ValidateAddons(raw.addons),
		pos = raw.pos,
		ang = math.NormalizeAngle(ang),
		name = isstring(raw.name) and string.sub(raw.name, 1, 128) or "",
		speed = speed,
		cps = checkpoints,
		rules = Beatrun_ValidateRules(raw.rules),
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

function Beatrun_DecodeCourse(json)
	local data = Beatrun_ParseCourse(json)
	if not istable(data) then return nil, "not a course" end

	local raw = data
	local inner = json

	if data.version ~= nil then
		if data.version ~= COURSE_VERSION then return nil, "it was made in a newer version of Beatrun" end

		inner = data.course
		raw = Beatrun_ParseCourse(inner)

		if not istable(raw) then return nil, "not a course" end
	end

	-- Only the old array has a list of props under 1
	if raw.props == nil then raw = Beatrun_UnpackCourse(raw) end

	raw.version = data.version or 1
	raw.inner = inner

	if data.version then
		raw.name = data.name
		raw.map = data.map
		raw.mapversion = data.mapversion
		raw.authortime = data.authortime
		raw.addons = data.addons
	end

	return raw, util.CRC(inner)
end

-- A course file as it's saved on disk or sent by the database: LZMA or plain JSON
function Beatrun_CheckCourseData(data)
	if not isstring(data) then return nil, "no data" end

	local json = util.Decompress(data, COURSE_MAX_SIZE) or data

	local raw, err = Beatrun_DecodeCourse(json)
	if not raw then return nil, err end

	return Beatrun_ValidateCourse(raw)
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
