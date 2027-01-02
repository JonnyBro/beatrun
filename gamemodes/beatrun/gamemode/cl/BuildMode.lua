local mousex = 0
local mousey = 0

local campos = Vector()
local camang = Angle()
local camspeed = 600
local flymode = false
local camcontrol = false
local orbitpivot = nil
local pressedui = false
local pressed = nil

local function CameraFOV()
	return GetConVar("Beatrun_FOV"):GetInt()
end

local function CursorVector()
	if camcontrol then return camang:Forward() end

	-- The view FOV is for a 4:3 screen, AimVector needs the real one
	local w, h = ScrW(), ScrH()
	local fov = math.deg(math.atan(math.tan(math.rad(CameraFOV() * 0.5)) * w / h * 0.75)) * 2
	local x, y = input.GetCursorPos()

	return util.AimVector(camang, fov, x, y, w, h)
end

function BuildModeGetCamera()
	return campos, CursorVector(), camang
end

local function TraceFilter(ent)
	return ent ~= LocalPlayer() and not BuildModeHidden[ent]
end

local function CursorTrace()
	return util.QuickTrace(campos, CursorVector() * 100000, TraceFilter)
end

local pickpad = Vector(8, 8, 8)
local cpmins, cpmaxs = Vector(-24, -24, 0), Vector(24, 24, 48)

-- Traces miss thin ziplines and hit huge checkpoints, so course entities are checked by their boxes
local function PickEntity(silent)
	local dir = CursorVector() * 100000

	local tr = util.TraceLine({
		start = campos,
		endpos = campos + dir,
		filter = function(ent) return TraceFilter(ent) and not buildmode_ents[ent:GetClass()] end
	})

	local picked, closest = nil, tr.Fraction

	if IsValid(tr.Entity) and (tr.Entity:GetClass() == "prop_physics" or BuildModeEntitySpawnable(tr.Entity)) and not BuildModeLocked[tr.Entity] then picked = tr.Entity end

	for class, _ in pairs(buildmode_ents) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			if ent:IsDormant() or ent:GetNW2Bool("BRProtected") or BuildModeHidden[ent] or BuildModeLocked[ent] then continue end

			local mins, maxs = ent:GetCollisionBounds()
			if class == "tt_cp" then mins, maxs = cpmins, cpmaxs end
			if class == "br_laser" then mins, maxs = vector_origin, vector_origin end

			local _, _, fraction = util.IntersectRayWithOBB(campos, dir, ent:GetPos(), ent:GetAngles(), mins - pickpad, maxs + pickpad)

			if fraction and fraction > 0 and fraction < closest then picked, closest = ent, fraction end
		end
	end

	local owner = picked and BuildModeTakenBy(picked)
	if not owner then return picked, campos + dir * closest end

	if not silent then BuildModeNotifyTaken(owner) end
end

PlaceStartPos = nil
PlaceEndPos = nil
PlaceAxisLock = 0

local function PlacingRing() return BuildModeIndex == "tt_cp" and BuildModePlaceRing end

local function CheckpointPose()
	local tr = CursorTrace()
	local normal = tr.HitNormal

	if not PlacingRing() then
		local flat = normal.z > 0.7 or normal:IsZero()

		return tr.HitPos, flat and Angle() or BuildModeBalanceAngle(vector_origin, normal)
	end

	local distance = BuildModeGetState().distance
	local pos = campos + CursorVector() * distance

	if tr.HitPos:Distance(campos) < distance then pos = tr.HitPos + normal * 80 end

	for i = 1, 3 do pos[i] = BuildModeSnapToGrid(pos[i]) end

	local facing = Angle(BuildModeAngle.p, BuildModeSnapAngle(camang.y) + BuildModeAngle.y, 0)

	return pos, BuildModeBalanceAngle(vector_origin, facing:Forward())
end

local function PlaceCheckpoint()
	local pos, ang = CheckpointPose()

	net.Start("BuildMode_Checkpoint")
		net.WriteFloat(pos.x)
		net.WriteFloat(pos.y)
		net.WriteFloat(pos.z)
		net.WriteAngle(ang)
		net.WriteBool(PlacingRing())
	net.SendToServer()

	timer.Simple(0.1, function()
		LoadCheckpoints()
	end)

	BuildModePlaceDelay = CurTime() + 0.05
end

entplacefunc_cl = {
	tt_cp = function()
		PlaceCheckpoint()

		return true
	end,
	br_ladder = function()
		if not PlaceStartPos then
			PlaceAxisLock = 3
			PlaceStartPos = Vector(BuildModePos)

			return true
		end

		net.Start("BuildMode_Place")
			net.WriteUInt(65535, 16)
			net.WriteString(BuildModeIndex)
			net.WriteFloat(PlaceStartPos.x)
			net.WriteFloat(PlaceStartPos.y)
			net.WriteFloat(PlaceStartPos.z)
			net.WriteAngle(BuildModeAngle)
			net.WriteVector(BuildModePos)
		net.SendToServer()

		surface.PlaySound("buttonclick.ogg")

		BuildModePlaceDelay = CurTime() + 0.05
		PlaceStartPos = nil
		PlaceEndPos = nil
		PlaceAxisLock = 0

		return true
	end,
	br_zipline = function()
		if not PlaceStartPos then
			PlaceAxisLock = 0
			PlaceStartPos = Vector(BuildModePos)

			return true
		end

		net.Start("BuildMode_Place")
			net.WriteUInt(65535, 16)
			net.WriteString(BuildModeIndex)
			net.WriteFloat(PlaceStartPos.x)
			net.WriteFloat(PlaceStartPos.y)
			net.WriteFloat(PlaceStartPos.z)
			net.WriteAngle(BuildModeAngle)
			net.WriteVector(BuildModePos)
			net.WriteBool(input.IsKeyDown(KEY_LSHIFT))
		net.SendToServer()

		surface.PlaySound("buttonclick.ogg")

		BuildModePlaceDelay = CurTime() + 0.05
		PlaceStartPos = nil
		PlaceEndPos = nil
		PlaceAxisLock = 0

		return true
	end,
	br_swingrope = function()
		if not PlaceStartPos then
			PlaceAxisLock = -3
			PlaceStartPos = Vector(BuildModePos)

			return true
		end

		net.Start("BuildMode_Place")
			net.WriteUInt(65535, 16)
			net.WriteString(BuildModeIndex)
			net.WriteFloat(PlaceStartPos.x)
			net.WriteFloat(PlaceStartPos.y)
			net.WriteFloat(PlaceStartPos.z)
			net.WriteAngle(BuildModeAngle)
			net.WriteVector(BuildModePos)
		net.SendToServer()

		surface.PlaySound("buttonclick.ogg")

		BuildModePlaceDelay = CurTime() + 0.05
		PlaceStartPos = nil
		PlaceEndPos = nil
		PlaceAxisLock = 0

		return true
	end,
	br_balance = function()
		if not PlaceStartPos then
			PlaceAxisLock = 0
			PlaceStartPos = Vector(BuildModePos)

			return true
		end

		net.Start("BuildMode_Place")
			net.WriteUInt(65535, 16)
			net.WriteString(BuildModeIndex)
			net.WriteFloat(PlaceStartPos.x)
			net.WriteFloat(PlaceStartPos.y)
			net.WriteFloat(PlaceStartPos.z)
			net.WriteAngle(BuildModeBalanceAngle(PlaceStartPos, BuildModePos))
			net.WriteVector(BuildModePos)
		net.SendToServer()

		surface.PlaySound("buttonclick.ogg")

		BuildModePlaceDelay = CurTime() + 0.05
		PlaceStartPos = nil
		PlaceEndPos = nil
		PlaceAxisLock = 0

		return true
	end
}

BuildModePlaceDelay = 0
BuildModePlaceAI = false
BuildModePlaceRing = false
BuildMode = false
GhostModel = nil
BuildModeIndex = 0

local GhostColor = Color(255, 255, 255, 200)

BuildModeAngle = Angle()
BuildModePos = Vector()

local usedown = false
local mousedown = false
local axislock = 0

local axislist = { "x", "y", "z" }
local axiscolors = { Color(255, 0, 0), Color(0, 255, 0), Color(0, 0, 255) }

local axisdisplay1 = Vector()
local axisdisplay2 = Vector()
local aimvector = Vector()
local dragstartx = 0
local dragstarty = 0
local dragging = false
local dragoffset = Vector()

buildmode_placed = buildmode_placed or {}
buildmode_selected = {}

local keytime = 0

local ZiplineStart = nil
local ziplinemins = Vector(-8, -8, -8)
local ziplinemaxs = Vector(8, 8, 8)

local placedistance = 1000
local adjustingDistance = false

function BuildModeRotatedCenter(mins, maxs, ang)
	local center = (mins + maxs) * 0.5
	center:Rotate(ang)

	return center
end

local gridsizes = { 0, 4, 8, 16, 32, 64 }
local gridindex = 1

function BuildModeGridSize()
	return gridsizes[gridindex]
end

function BuildModeSnapToGrid(value)
	local grid = gridsizes[gridindex]
	if grid == 0 then return value end

	return math.Round(value / grid) * grid
end

local anglesteps = { 0, 1, 5, 10, 15, 22.5, 30, 45, 90 }
local anglestepindex = 5

function BuildModeAngleStep()
	return anglesteps[anglestepindex]
end

function BuildModeSnapAngle(value)
	local step = input.IsKeyDown(KEY_LCONTROL) and 1 or BuildModeAngleStep()
	if step == 0 then return value end

	return math.Round(value / step) * step
end

-- One press or wheel notch, 1 degree if the step is off
local function TurnAngle(axis, sign)
	local step = input.IsKeyDown(KEY_LCONTROL) and 1 or math.max(BuildModeAngleStep(), 1)

	BuildModeAngle:RotateAroundAxis(axis, step * sign)
end

function BuildModeGetState()
	return {
		dragging = dragging,
		axis = axislock > 0 and axislist[axislock] or nil,
		distance = placedistance,
		grid = gridsizes[gridindex],
		camera = camcontrol,
		secondPoint = PlaceStartPos ~= nil,
		selected = table.Count(buildmode_selected)
	}
end

surface.CreateFont("BuildMode", {
	font = "D-DIN",
	shadow = false,
	blursize = 0,
	underline = false,
	rotary = false,
	strikeout = false,
	additive = false,
	antialias = true,
	extended = false,
	scanlines = 0,
	italic = false,
	outline = false,
	symbol = false,
	weight = 500,
	size = ScreenScale(10)
})

function BuildModeCreateGhost()
	if not IsValid(GhostModel) then
		GhostModel = ClientsideModel(BuildModeItemModel(BuildModeIndex), RENDERGROUP_TRANSLUCENT)
	else
		return
	end

	GhostModel:SetColor(GhostColor)
	GhostModel:SetRenderMode(RENDERMODE_TRANSCOLOR)
	GhostModel:SetNoDraw(true)

	BuildModeCustomPropMat(GhostModel)
end

function BuildModeUpdateGhost()
	if BuildModeIndex == 0 then
		SafeRemoveEntity(GhostModel)

		return
	end

	BuildModeCreateGhost()

	GhostModel:SetModel(BuildModeItemModel(BuildModeIndex))

	BuildModeCustomPropMat(GhostModel)
end

local trace = {}
local tracer = {}
local worldaxes = { Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1) }

function BuildModeGhost()
	if ZiplineStart then
		render.DrawWireframeBox(ZiplineStart, angle_zero, ziplinemins, ziplinemaxs, color_white, true)
	end

	if BuildModeIndex == 0 then return end
	if BeatrunUI.IsCursorOverUI() then return end

	BuildModeCreateGhost()

	local eyepos = campos
	local eyeang = camang
	local mins, maxs = GhostModel:GetRenderBounds()

	aimvector = CursorVector()

	local closer, farther = BuildModeKeyDown("closer"), BuildModeKeyDown("farther")

	if closer or farther then
		local speed = 400 * FrameTime() * (input.IsKeyDown(KEY_LALT) and 0.1 or 1)

		if not adjustingDistance then
			adjustingDistance = true

			trace.start = eyepos
			trace.endpos = eyepos + aimvector * 100000
			trace.filter = TraceFilter
			trace.output = tracer

			util.TraceLine(trace)

			placedistance = math.min(placedistance, eyepos:Distance(tracer.HitPos))
		end

		placedistance = math.Clamp(placedistance + (farther and speed or -speed), 16, 100000)
	else
		adjustingDistance = false
	end

	trace.start = eyepos
	trace.endpos = eyepos + aimvector * (not PlaceStartPos and placedistance or PlaceStartPos:Distance(campos))
	trace.filter = TraceFilter
	trace.output = tracer

	util.TraceLine(trace)

	local ghostpos = tracer.HitPos

	local center = Vector(ghostpos)
	center.z = center.z + (maxs.z - mins.z) / 2

	local rotatedcenter = BuildModeRotatedCenter(mins, maxs, BuildModeAngle)
	local shifts = {}

	if isnumber(BuildModeIndex) or BuildModeIsCustomModel(BuildModeIndex) then
		local boxmins, boxmaxs = BuildModeWorldBox(-rotatedcenter, BuildModeAngle, mins, maxs)

		-- Next to the side of a prop and not halfway into it
		if BuildModeFaceSnapOn() and IsValid(tracer.Entity) and tracer.Entity:GetClass() == "prop_physics" then
			local normal, out = tracer.HitNormal, 0

			for i = 1, 3 do out = out + math.abs(normal[i]) * boxmaxs[i] end

			center = ghostpos + normal * out
		end

		shifts = BuildModeFaceShifts(boxmins + center, boxmaxs + center, worldaxes, {})
	end

	center.x = shifts[1] and center.x + shifts[1] or BuildModeSnapToGrid(center.x)
	center.y = shifts[2] and center.y + shifts[2] or BuildModeSnapToGrid(center.y)
	center.z = center.z + (shifts[3] or 0)

	local origin = center - rotatedcenter

	if axislock > 0 then
		BuildModePos[axislist[axislock]] = origin[axislist[axislock]]
	else
		BuildModePos:Set(origin)
	end

	if PlaceStartPos and PlaceAxisLock and math.abs(PlaceAxisLock) > 0 then
		local mul = PlaceAxisLock > 0 and 1 or -1

		if PlaceAxisLock == 1 then
			BuildModePos = PlaceStartPos + BuildModeAngle:Forward() * BuildModePos:Distance(PlaceStartPos) * mul
		elseif PlaceAxisLock == 2 then
			BuildModePos = PlaceStartPos + -BuildModeAngle:Forward() * BuildModePos:Distance(PlaceStartPos) * mul
		else
			BuildModePos = PlaceStartPos + BuildModeAngle:Up() * BuildModePos:Distance(PlaceStartPos) * mul
		end
	end

	GhostModel:SetPos(BuildModePos)
	GhostModel:SetAngles(BuildModeAngle)

	if BuildModeIndex == "br_spawn" then
		BuildModeDrawPlaced("br_spawn", CursorTrace().HitPos, Angle(0, camang.y + BuildModeAngle.y, 0))
	elseif buildmode_ents[BuildModeIndex] then
		-- A checkpoint is placed right under the cursor
		local placepos, placeang = BuildModePos, BuildModeAngle
		if BuildModeIndex == "tt_cp" then placepos, placeang = CheckpointPose() end

		BuildModeDrawPlaced(BuildModeIndex, placepos, placeang, PlaceStartPos)

		if BuildModeIndex ~= "tt_cp" and entplacefunc_cl[BuildModeIndex] then render.DrawWireframeBox(BuildModePos, angle_zero, ziplinemins, ziplinemaxs, color_white, true) end
	else
		GhostModel:DrawModel()

		render.DrawWireframeBox(BuildModePos, BuildModeAngle, mins, maxs, color_white, true)
	end

	if PlaceStartPos then
		render.SetColorMaterial()
		render.DrawBeam(PlaceStartPos, BuildModePos, 2, 0, 1, BEATRUN_ACCENT)
	end

	if axislock > 0 then
		axisdisplay1:Set(BuildModePos)

		local num = axisdisplay1[axislist[axislock]]
		axisdisplay1[axislist[axislock]] = num + 200

		axisdisplay2:Set(BuildModePos)
		axisdisplay2[axislist[axislock]] = num - 200

		render.DrawLine(axisdisplay2, axisdisplay1, axiscolors[axislock])
	end

	render.DrawLine(tracer.StartPos + eyeang:Forward() * 5, ghostpos, axiscolors[3])
end

-- There can be only one, so this moves it if it's already placed
local function PlaceSpawn()
	local spawn = BuildModeFindSpawn()

	if spawn then
		if BuildModeLocked[spawn] then return BeatrunUI.Notify("#beatrun.buildmode.spawnlocked", NOTIFY_ERROR, 3) end

		local owner = BuildModeTakenBy(spawn)
		if owner then return BuildModeNotifyTaken(owner) end
	end

	local pos = CursorTrace().HitPos

	net.Start("BuildMode_Place")
		net.WriteUInt(65535, 16)
		net.WriteString("br_spawn")
		net.WriteFloat(pos.x)
		net.WriteFloat(pos.y)
		net.WriteFloat(pos.z)
		net.WriteAngle(Angle(0, camang.y + BuildModeAngle.y, 0))
	net.SendToServer()

	surface.PlaySound("buttonclick.ogg")

	BuildModeIndex = 0
	BuildModeUpdateGhost()

	-- The button is still held, it shouldn't start a box
	pressedui = true
end

local courseholder = {}
local coursecallback
local coursewarnings = {}
local courseseq = 0
local savedseq = -1
local autosavefailed = false

-- The server builds the course: far entities don't reach the client or have old positions on it
function RequestCourse(name, speed, callback)
	coursecallback = callback

	net.Start("BuildMode_SaveCourse")
		net.WriteString(name)
		net.WriteUInt(speed or 0, 11)
	net.SendToServer()
end

net.Receive("BuildMode_CourseWarnings", function()
	coursewarnings = net.ReadTable(true)
	courseseq = net.ReadUInt(32)
end)

net.Receive("BuildMode_SaveCourse", function()
	local data = Beatrun_ReadCourseChunk(courseholder)
	if not data or not coursecallback then return end

	local callback = coursecallback
	coursecallback = nil

	callback(util.Decompress(data), coursewarnings)
end)

local AUTOSAVE_LIMIT = 3
local autosaveholder = {}

net.Receive("BuildMode_Autosave", function()
	local data = Beatrun_ReadCourseChunk(autosaveholder)
	if not data then return end

	local dir = string.format("beatrun/courses/%s/autosave/", game.GetMap())

	file.CreateDir(dir)

	autosavefailed = not file.Write(dir .. os.time() .. ".txt", data)

	if autosavefailed then
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.save.failed", NOTIFY_ERROR, 5)

		return
	end

	for i, filename in ipairs(file.Find(dir .. "*.txt", "DATA", "namedesc")) do
		if i > AUTOSAVE_LIMIT then file.Delete(dir .. filename, "DATA") end
	end
end)

-- Only the client knows these
local function AddLocalInfo(json)
	local course, courseid = Beatrun_DecodeCourse(json)
	if not course then return json end

	local time = Beatrun_LocalTime(courseid)
	if time and time < (course.authortime or math.huge) then course.authortime = time end

	-- The old ones stay: the course can have things from addons that aren't installed here
	course.addons = Beatrun_ValidateAddons(table.Add(Beatrun_ValidateAddons(course.addons), Beatrun_FindAddons(course)))

	return Beatrun_EncodeCourse(course, course.inner)
end

function SaveCourse(name, speed, callback)
	RequestCourse(name, speed, function(json)
		json = AddLocalInfo(json)

		local id = util.CRC(json)
		local dir = string.format("beatrun/courses/%s/", game.GetMap())

		file.CreateDir(dir)

		local saved = file.Write(dir .. id .. ".txt", util.Compress(json))

		if saved then savedseq = courseseq end

		callback(saved and id or nil)
	end)
end

-- Nothing for a course without changes, otherwise if it's saved and when the last autosave was
function BuildModeSaveState()
	local seq = GetGlobal2Int("BREditSeq")

	if seq == savedseq then return true end
	if seq == GetGlobal2Int("BRCleanSeq") then return end

	local autosaved = LocalPlayer():GetNW2Float("BRAutosaved")

	return false, autosaved > 0 and not autosavefailed and CurTime() - autosaved or nil
end

local function CheckCourse(json)
	local save = Beatrun_DecodeCourse(json)
	local course, err = Beatrun_ValidateCourse(save)

	if not course then return print("[BR] This course won't load: " .. err) end

	local checkpoints = #ents.FindByClass("tt_cp")
	local lists = {
		{ "props", #save.props, #course.props },
		{ "checkpoints", checkpoints, #course.cps },
		{ "entities", #save.entities, #course.entities },
		{ "vehicles and NPCs", #save.spawnables, #course.spawnables }
	}

	for _, v in ipairs(lists) do
		print(string.format("[BR] %s: %d placed, %d saved%s", v[1], v[2], v[3], v[2] == v[3] and "" or " - SOME ARE LOST"))
	end
end

concommand.Add("beatrun_checkcourse", function() RequestCourse("check", 0, CheckCourse) end)

local function IsCourseLoadable(data)
	local course, err = Beatrun_CheckCourseData(data)
	if course then return true end

	BeatrunUI.Notify(language.GetPhrase("beatrun.coursesmenu.notification.invalid"):format(err), NOTIFY_ERROR, 6)
	print("[BR] Course rejected: " .. err)

	return false
end

function LoadCourse(filename, edit)
	local dir = string.format("beatrun/courses/%s/", game.GetMap())
	local raw = file.Read(dir .. filename, "DATA")
	local save = util.Compress(raw)

	if not save then
		print("NON-EXISTENT SAVE: ", filename)

		return
	end

	if not IsCourseLoadable(raw) then return end

	net.Start("BuildMode_EditCourse")
		net.WriteBool(edit or false)
	net.SendToServer()

	Beatrun_SendCourseChunks("BuildMode_ReadCourse", save)
end

function LoadCourseRaw(data, edit)
	if not data or not IsCourseLoadable(data) then return false end

	net.Start("BuildMode_EditCourse")
		net.WriteBool(edit or false)
	net.SendToServer()

	Beatrun_SendCourseChunks("BuildMode_ReadCourse", data)

	return true
end

net.Receive("BuildMode_Sync", function()
	local x = net.ReadFloat()
	local y = net.ReadFloat()
	local z = net.ReadFloat()
	local ang = net.ReadFloat()
	local name = net.ReadString()
	local id = net.ReadString()
	local speed = net.ReadInt(11)
	local authortime = net.ReadDouble()
	local isNew = id ~= Course_ID

	Course_StartPos:SetUnpacked(x, y, z)

	Course_StartAng = ang
	Course_Name = name
	Course_ID = id or Course_ID
	Course_Speed = speed
	Course_AuthorTime = authortime
	Course_Rules = Beatrun_ValidateRules(util.JSONToTable(net.ReadString()))

	if isNew then Beatrun_NotifyRules() end
end)

function BuildModeCanSelect(ent)
	return IsValid(ent) and not ent:GetNW2Bool("BRProtected") and not BuildModeHidden[ent] and not BuildModeLocked[ent] and not BuildModeTakenBy(ent)
end

-- Carries the selection with the cursor
local function StartGrab()
	if BuildModeIndex ~= 0 or dragging then return end

	local first = nil

	for k, _ in pairs(buildmode_selected) do
		if IsValid(k) then
			first = first or k

			k.dragorigpos = k:GetPos()
			k.dragorigang = k:GetAngles()
		end
	end

	if not first then return end

	BuildModeAngle:Set(angle_zero)

	dragging = true

	cam.Start3D()
		local w2s = first:GetPos():ToScreen()

		input.SetCursorPos(w2s.x, w2s.y)
	cam.End3D()
end

local grabcopies = false

net.Receive("BuildMode_Duplicate", function()
	local indexes = {}

	for i = 1, net.ReadUInt(16) do indexes[i] = net.ReadUInt(16) end

	-- The copies themselves can come later than this message
	timer.Simple(0.15, function()
		LoadCheckpoints()

		if not BuildMode or dragging or BuildModeGizmoActive() then return end

		table.Empty(buildmode_selected)

		for _, index in ipairs(indexes) do
			local ent = Entity(index)
			if IsValid(ent) then buildmode_selected[ent] = true end
		end

		if grabcopies then StartGrab() end

		grabcopies = false
	end)
end)

local function DuplicateSelected(grab)
	if camcontrol or dragging or table.IsEmpty(buildmode_selected) then return end

	grabcopies = grab

	local props = {}
	local ents = {}

	for k, _ in pairs(buildmode_selected) do
		if buildmode_ents[k:GetClass()] then
			table.insert(ents, k)
		else
			table.insert(props, k)
		end
	end

	net.Start("BuildMode_Duplicate")
		net.WriteTable(props)
		net.WriteTable(ents)
	net.SendToServer()

	timer.Simple(0.1, LoadCheckpoints)
end

-- 0 undoes the last action
local function Undo(seq)
	net.Start("BuildMode_Undo")
		net.WriteUInt(seq, 32)
	net.SendToServer()
end

net.Receive("BuildMode_Deleted", function()
	local seq = net.ReadUInt(32)
	local text = language.GetPhrase("beatrun.buildmode.deleted"):format(net.ReadUInt(16))

	BeatrunUI.Notify(text, NOTIFY_UNDO, 6, "deleted" .. seq, { text = "#beatrun.buildmode.hint.undo", onClick = function() Undo(seq) end })

	timer.Simple(0.1, LoadCheckpoints)
end)

-- By the action's id from BuildModeKeys.lua
buildmodeinputs = {
	move = function()
		BuildModeTool = "move"
	end,
	rotate = function()
		BuildModeTool = "rotate"
	end,
	selectall = function()
		if dragging then return end

		for _, ent in ipairs(buildmode_placed) do
			if BuildModeCanSelect(ent) then buildmode_selected[ent] = true end
		end
	end,
	floor = function()
		if not dragging then BuildModeDropToFloor() end
	end,
	resetangle = function()
		BuildModeAngle:Set(angle_zero)
	end,
	axis = function()
		axislock = axislock + 1

		if axislock > 3 then
			axislock = 0
		end
	end,
	axes = function()
		BuildModeLocalAxes = not BuildModeLocalAxes

		surface.PlaySound("buttonrollover.ogg")
	end,
	tiltx = function()
		TurnAngle(Vector(1, 0, 0), 1)

		surface.PlaySound("buttonrollover.ogg")
	end,
	tiltxback = function()
		TurnAngle(Vector(1, 0, 0), -1)

		surface.PlaySound("buttonrollover.ogg")
	end,
	tilty = function()
		TurnAngle(Vector(0, 1, 0), 1)

		surface.PlaySound("buttonrollover.ogg")
	end,
	tiltyback = function()
		TurnAngle(Vector(0, 1, 0), -1)

		surface.PlaySound("buttonrollover.ogg")
	end,
	focus = function()
		BuildModeFocus()
	end,
	checkpoint = function()
		if CurTime() >= BuildModePlaceDelay then PlaceCheckpoint() end
	end,
	copy = function()
		DuplicateSelected(false)
	end,
	copymove = function()
		DuplicateSelected(true)
	end,
	delete = function()
		if not dragging then
			local props = {}

			for k, _ in pairs(buildmode_selected) do
				table.insert(props, k)

				buildmode_selected[k] = nil
			end

			net.Start("BuildMode_Delete")
				net.WriteTable(props)
			net.SendToServer()
		end
	end,
	highlight = function()
		if not dragging then
			local props = {}

			for k, _ in pairs(buildmode_selected) do
				if k:GetClass() == "prop_physics" and not buildmode_propmatsblacklist[buildmode_props_index[k:GetModel()]] then
					table.insert(props, k)
				end
			end

			if #props > 0 then
				net.Start("BuildMode_Highlight")
					net.WriteTable(props)
				net.SendToServer()
			end
		end
	end,
	savebuild = function()
		if table.Count(buildmode_selected) == 0 then return end

		local save = {}
		local startpos = nil

		for k, _ in pairs(buildmode_selected) do
			startpos = startpos or k:GetPos()

			if buildmode_props_index[k:GetModel()] then
				table.insert(save, {
					model = buildmode_props_index[k:GetModel()],
					pos = k:GetPos() - startpos,
					ang = k:GetAngles()
				})
			end
		end

		if #save == 0 then return BeatrunUI.Notify("#beatrun.buildmode.savebuild.nothing", NOTIFY_ERROR, 5) end

		local jsonsave = util.TableToJSON(save)

		file.CreateDir("beatrun/savedbuilds")
		file.Write("beatrun/savedbuilds/save.txt", jsonsave)

		local skipped = table.Count(buildmode_selected) - #save
		local text = language.GetPhrase("beatrun.buildmode.savebuild." .. (skipped > 0 and "skipped" or "saved"))

		BeatrunUI.Notify(text:format(#save, skipped), NOTIFY_HINT, 5)
	end,
	pastebuild = function()
		local save = file.Read("beatrun/savedbuilds/save.txt", "DATA")
		if not save then return end

		Beatrun_SendCourseChunks("BuildMode_ReadSave", util.Compress(save))
	end,
	grid = function()
		gridindex = gridindex % #gridsizes + 1

		surface.PlaySound("buttonrollover.ogg")
	end,
	anglestep = function()
		local back = BuildModeShiftDown() and -1 or 1
		anglestepindex = (anglestepindex - 1 + back) % #anglesteps + 1

		surface.PlaySound("buttonrollover.ogg")
	end,
	facesnap = function()
		BuildModeFaceSnap = not BuildModeFaceSnap

		surface.PlaySound("buttonrollover.ogg")
	end,
	hideui = function()
		BuildModeToggleUI()
	end,
	lock = function()
		if not dragging then BuildModeForSelected(BuildModeSetLocked) end
	end,
	list = function()
		BuildModeToggleList()
	end,
	undo = function()
		Undo(0)
	end,
	redo = function()
		net.Start("BuildMode_Redo")
		net.SendToServer()
	end,
	hide = function()
		if not dragging then BuildModeForSelected(BuildModeSetHidden) end
	end,
	help = function()
		BuildModeToggleHelp()
	end,
	ring = function()
		if BuildModeIndex ~= "tt_cp" then return end

		BuildModePlaceRing = not BuildModePlaceRing

		surface.PlaySound("buttonrollover.ogg")
	end,
	ai = function()
		local npcs = {}

		for k, _ in pairs(buildmode_selected) do
			if IsValid(k) and k:IsNPC() then table.insert(npcs, k) end
		end

		if #npcs > 0 then
			net.Start("BuildMode_ToggleAI")
				net.WriteTable(npcs)
			net.SendToServer()
		else
			BuildModePlaceAI = not BuildModePlaceAI
		end

		surface.PlaySound("buttonrollover.ogg")
	end
}

net.Receive("BuildMode_Undone", function()
	local kind = net.ReadString()
	local count = net.ReadUInt(16)
	local skipped = net.ReadUInt(16)
	local prefix = net.ReadBool() and "beatrun.buildmode.redo." or "beatrun.buildmode.undo."

	if kind == "" then
		BeatrunUI.Notify("#" .. prefix .. "nothing", NOTIFY_HINT, 3)

		return
	end

	if skipped > 0 then BeatrunUI.Notify(language.GetPhrase("beatrun.buildmode.undo.skipped"):format(skipped), NOTIFY_ERROR, 5) end
	if count == 0 then return end

	BeatrunUI.Notify(language.GetPhrase(prefix .. kind):format(count), NOTIFY_UNDO, 3)
	surface.PlaySound("buttons/button15.wav")

	timer.Simple(0.1, LoadCheckpoints)
end)

local function ChangeCameraSpeed(mult)
	camspeed = math.Clamp(camspeed * mult, 50, 5000)
end

buildmodeinputsmouse = {
	[MOUSE_MIDDLE] = function()
		flymode = not flymode
	end,
	[MOUSE_LEFT] = function()
		CloseDermaMenus()

		if BuildModeGizmoPress() then return end
		if BuildModeIndex == "br_spawn" then return PlaceSpawn() end

		if BuildModeSpawnable(BuildModeIndex) then
			if CurTime() < BuildModePlaceDelay then return end

			net.Start("BuildMode_Place")
				net.WriteUInt(65533, 16)
				net.WriteString(BuildModeIndex)
				net.WriteFloat(BuildModePos.x)
				net.WriteFloat(BuildModePos.y)
				net.WriteFloat(BuildModePos.z)
				net.WriteAngle(BuildModeAngle)
				net.WriteVector(BuildModePos)
				net.WriteBool(not BuildModePlaceAI)
			net.SendToServer()

			surface.PlaySound("buttonclick.ogg")

			BuildModePlaceDelay = CurTime() + 0.05
		elseif BuildModeIsCustomModel(BuildModeIndex) then
			if CurTime() < BuildModePlaceDelay then return end

			net.Start("BuildMode_Place")
				net.WriteUInt(65534, 16)
				net.WriteString(BuildModeIndex)
				net.WriteFloat(BuildModePos.x)
				net.WriteFloat(BuildModePos.y)
				net.WriteFloat(BuildModePos.z)
				net.WriteAngle(BuildModeAngle)
			net.SendToServer()

			surface.PlaySound("buttonclick.ogg")

			BuildModePlaceDelay = CurTime() + 0.05
		elseif isstring(BuildModeIndex) then
			local noplace = false

			if entplacefunc_cl[BuildModeIndex] then
				noplace = entplacefunc_cl[BuildModeIndex]()
			end

			if not noplace then
				net.Start("BuildMode_Place")
					net.WriteUInt(65535, 16)
					net.WriteString(BuildModeIndex)
					net.WriteFloat(BuildModePos.x)
					net.WriteFloat(BuildModePos.y)
					net.WriteFloat(BuildModePos.z)
					net.WriteAngle(BuildModeAngle)
				net.SendToServer()

				surface.PlaySound("buttonclick.ogg")

				BuildModePlaceDelay = CurTime() + 0.05
			end
		elseif BuildModeIndex > 0 then
			if CurTime() < BuildModePlaceDelay then return end

			net.Start("BuildMode_Place")
				net.WriteUInt(BuildModeIndex, 16)
				net.WriteFloat(BuildModePos.x)
				net.WriteFloat(BuildModePos.y)
				net.WriteFloat(BuildModePos.z)
				net.WriteAngle(BuildModeAngle)
			net.SendToServer()

			surface.PlaySound("buttonclick.ogg")

			BuildModePlaceDelay = CurTime() + 0.05
		end

		if dragging then
			local selected = {}

			dragging = false

			if table.Count(buildmode_selected) > 0 then
				for k, _ in pairs(buildmode_selected) do
					if IsValid(k) then
						selected[k] = {
							pos = k:GetRenderOrigin(),
							ang = k:GetRenderAngles()
						}
					end
				end

				net.Start("BuildMode_Drag")
					net.WriteTable(selected)
				net.SendToServer()

				BuildModeClearPreview(selected)
			end

			axislock = 0

			surface.PlaySound("buttonclick.ogg")

			return
		end

		if BuildModeIndex == 0 and not camcontrol then
			local ent, point = PickEntity()
			local ctrl = input.IsKeyDown(KEY_LCONTROL)

			if ent then pressed = { ent = ent, point = point, x = mousex, y = mousey, ctrl = ctrl } end

			-- With Ctrl, Shift or on a selected object it isn't clear yet if it's a click or a drag
			if ent and (ctrl or input.IsKeyDown(KEY_LSHIFT) or buildmode_selected[ent]) then return end

			if not ctrl then table.Empty(buildmode_selected) end
			if ent then buildmode_selected[ent] = true end
		end
	end,
	[MOUSE_RIGHT] = function()
		BuildModeGizmoCancel()

		if dragging and table.Count(buildmode_selected) > 0 then
			for k, _ in pairs(buildmode_selected) do
				if IsValid(k) then
					BuildModeStopPreview(k)
				end

				buildmode_selected[k] = nil
			end

			dragging = false
			axislock = 0
		end
	end,
	[MOUSE_WHEEL_DOWN] = function()
		if camcontrol and not usedown then
			ChangeCameraSpeed(0.8)
		elseif not usedown then
			TurnAngle(Vector(0, 0, 1), -1)

			surface.PlaySound("buttonrollover.ogg")
		else
			if not isnumber(BuildModeIndex) then BuildModeIndex = 0 end

			BuildModeIndex = BuildModeIndex - 1

			if BuildModeIndex < 0 then
				BuildModeIndex = #buildmode_props
			end

			BuildModeUpdateGhost()
		end
	end,
	[MOUSE_WHEEL_UP] = function()
		if camcontrol and not usedown then
			ChangeCameraSpeed(1.25)
		elseif not usedown then
			TurnAngle(Vector(0, 0, 1), 1)

			surface.PlaySound("buttonrollover.ogg")
		else
			if not isnumber(BuildModeIndex) then BuildModeIndex = 0 end

			BuildModeIndex = BuildModeIndex + 1

			if BuildModeIndex > #buildmode_props then
				BuildModeIndex = 0
			end

			BuildModeUpdateGhost()
		end
	end
}

local allowedbinds = { ["+menu"] = true, ["+showscores"] = true, beatrun_buildmode = true }
local blockedflybinds = { noclip = true, invnext = true, invprev = true }

function BuildModeInput(ply, bind, pressed, code)
	bind = string.lower(bind)

	if camcontrol then
		if blockedflybinds[bind] or string.StartWith(bind, "slot") then return true end
	elseif not allowedbinds[bind] then
		return true
	end
end

local function KeyAxis(positive, negative)
	return (input.IsButtonDown(BuildModeFlyKey(positive)) and 1 or 0) - (input.IsButtonDown(BuildModeFlyKey(negative)) and 1 or 0)
end

function BuildModeCameraThink()
	-- In fly mode the cursor is visible only when something else needs it: chat, a menu or the console
	if not camcontrol or vgui.CursorVisible() then return end

	local dir = camang:Forward() * KeyAxis("forward", "back") + camang:Right() * KeyAxis("right", "left")
	dir.z = dir.z + KeyAxis("up", "down")
	dir:Normalize()

	campos:Add(dir * camspeed * (input.IsButtonDown(BuildModeFlyKey("fast")) and 3 or 1) * RealFrameTime())
end

-- Turns the camera instead of the player
function BuildModeMouse(cmd, x, y)
	if camcontrol and not vgui.CursorVisible() then
		local offset = orbitpivot and WorldToLocal(orbitpivot, angle_zero, campos, camang)

		camang.p = math.Clamp(camang.p + y * GetConVar("m_pitch"):GetFloat(), -89, 89)
		camang.y = math.NormalizeAngle(camang.y - x * GetConVar("m_yaw"):GetFloat())

		if offset then
			offset:Rotate(camang)
			campos:Set(orbitpivot - offset)
		end
	end

	return true
end

function BuildModeCalcView(ply)
	-- The first person body, the player's own model is drawn instead
	if IsValid(BodyAnim) then BodyAnim:SetRenderOrigin(Vector(100000, 100000, 100000)) end

	return {
		origin = campos,
		angles = camang,
		fov = CameraFOV(),
		-- Not from the inside of the head
		drawviewer = campos:DistToSqr(ply:EyePos()) > 4096
	}
end

function BuildModePlay()
	if BuildMode and not BuildModeHasSpawn() then BeatrunUI.Notify("#beatrun.buildmode.play.nospawn", NOTIFY_HINT, 8) end

	net.Start("BuildMode_Play")
	net.SendToServer()
end

local playkeydown = false

hook.Add("Think", "BuildModePlayKey", function()
	local down = input.IsKeyDown(BuildModeGetBind("play").key)
	local pressed = down and not playkeydown and BuildModeKeyDown("play")
	playkeydown = down

	if not pressed or not BuildMode and not LocalPlayer().BuildModePlaying then return end
	if gui.IsGameUIVisible() or gui.IsConsoleVisible() or BeatrunUI.IsTyping() or LocalPlayer():IsTyping() or IsCoursesMenuOpen() then return end

	BuildModePlay()
end)

hook.Add("InitPostEntity", "buildmode_create_hook", function()
	timer.Simple(2, function()
		hook.Add("OnEntityCreated", "BuildModeProps", function(ent)
			if not ent:GetNW2Bool("BRProtected") and ent:GetClass() == "prop_physics" or buildmode_ents[ent:GetClass()] or ent:IsNPC() or ent:IsVehicle() then
				table.insert(buildmode_placed, ent)
			end
		end)
	end)
end)

local dragorigin = nil

local function CheckObjectDrag()
	local ent = pressed.ent

	if not IsValid(ent) or camcontrol or dragging or BuildModeIndex ~= 0 then
		pressed = nil
	elseif not mousedown then
		local ctrl = pressed.ctrl

		pressed = nil

		if ctrl then
			buildmode_selected[ent] = not buildmode_selected[ent] or nil
		else
			table.Empty(buildmode_selected)

			buildmode_selected[ent] = true
		end
	elseif math.abs(pressed.x - mousex) > 5 or math.abs(pressed.y - mousey) > 5 then
		-- With Ctrl it's a box even on top of an object
		if not pressed.ctrl then
			if not buildmode_selected[ent] then table.Empty(buildmode_selected) end

			buildmode_selected[ent] = true

			BuildModeGizmoGrab(pressed.point)
		end

		pressed = nil
	end
end

function BuildModeDrag()
	if pressed then CheckObjectDrag() end

	if not mousedown or pressed or pressedui or camcontrol or BuildModeIndex ~= 0 or BuildModeGizmoActive() then
		dragstarty = mousey
		dragstartx = mousex
	elseif math.abs(dragstartx - mousex) > 5 and not dragging then
		local w = mousex - dragstartx
		local h = mousey - dragstarty
		local x = dragstartx
		local y = dragstarty
		local flipx = false
		local flipy = false

		if w < 0 then
			w = -w
			x = x - w
			flipx = true
		end

		if h < 0 then
			h = -h
			y = y - h
			flipy = true
		end

		surface.SetDrawColor(ColorAlpha(BEATRUN_ACCENT, 40))
		surface.DrawRect(x, y, w, h)
		surface.SetDrawColor(BEATRUN_ACCENT)
		surface.DrawOutlinedRect(x, y, w, h, 1)

		cam.Start3D()
			for _, v in ipairs(buildmode_placed) do
				if BuildModeCanSelect(v) then
					local pos = v:GetRenderOrigin() or v:GetPos()
					local w2s = pos:ToScreen()
					local xcheck = flipx and x < w2s.x and w2s.x < w + x or not flipx and x < w2s.x and w2s.x < mousex
					local ycheck = flipy and y < w2s.y and w2s.y < h + y or not flipy and y < w2s.y and w2s.y < mousey

					if xcheck and ycheck then
						buildmode_selected[v] = true
					elseif not input.IsKeyDown(KEY_LCONTROL) then
						buildmode_selected[v] = nil
					end
				end
			end
		cam.End3D()

		dragorigin = nil
	end
end

function BuildModeSelect()
	if dragging then
		dragoffset:Set(CursorVector())

		if not dragorigin then
			dragorigin = dragoffset
		end
	end

	local f = nil

	for k, v in pairs(buildmode_selected) do
		f = f or k

		if not IsValid(k) then
			buildmode_selected[k] = nil
		elseif v then
			if dragging then
				local newpos = campos + dragoffset * f.dragorigpos:Distance(campos) - dragorigin
				local delta = newpos - f.dragorigpos - dragorigin

				delta.x = BuildModeSnapToGrid(delta.x)
				delta.y = BuildModeSnapToGrid(delta.y)
				delta.z = BuildModeSnapToGrid(delta.z)

				local offset = k.dragorigpos + delta

				if axislock > 0 then
					local a = offset[axislist[axislock]]

					offset:Set(k.dragorigpos)
					offset[axislist[axislock]] = a
				end

				local newang = k.dragorigang + BuildModeAngle
				local bmins, bmaxs = k:GetRenderBounds()

				offset = offset + BuildModeRotatedCenter(bmins, bmaxs, k.dragorigang) - BuildModeRotatedCenter(bmins, bmaxs, newang)

				BuildModePreview(k, offset, newang, k.GetStartPos and k:GetEndPos() + offset - k.dragorigpos)
			end

			local mins, maxs = k:GetRenderBounds()
			render.DrawWireframeBox(k:GetRenderOrigin() or k:GetPos(), k:GetRenderAngles() or k:GetAngles(), mins, maxs, color_white, true)
		end
	end

	if IsValid(f) and axislock > 0 then
		axisdisplay1:Set(f:GetPos())

		local num = axisdisplay1[axislist[axislock]]
		axisdisplay1[axislist[axislock]] = num + 200

		axisdisplay2:Set(f:GetPos())

		axisdisplay2[axislist[axislock]] = num - 200

		render.DrawLine(axisdisplay2, axisdisplay1, axiscolors[axislock])
	end
end

local color_npc_noai = Color(140, 140, 140)

function BuildModeDrawWorldTag(pos, text, color)
	local w2s = pos:ToScreen()
	if not w2s.visible then return end

	surface.SetFont("BeatrunUISmall")

	local tw, th = surface.GetTextSize(text)
	local pad = BeatrunUI.S(6)
	local x, y = math.floor(w2s.x - tw / 2 - pad), math.floor(w2s.y - th - pad * 3)

	surface.SetDrawColor(0, 0, 0, 170)
	surface.DrawRect(x, y, tw + pad * 2, th + pad)

	surface.SetDrawColor(color)
	surface.DrawRect(x, y, BeatrunUI.S(3), th + pad)

	draw.SimpleText(text, "BeatrunUISmall", x + pad + BeatrunUI.S(2), y + pad / 2, color_white)
end

function BuildModeHUDPaint()
	BuildModeDrag()

	if camcontrol then
		surface.SetDrawColor(color_white)
		surface.DrawRect(ScrW() * 0.5 - 1, ScrH() * 0.5 - 1, 3, 3)
	end

	-- Not Checkpoints: it doesn't know about the ones placed by other builders
	for _, v in ipairs(ents.FindByClass("tt_cp")) do
		if not BuildModeHidden[v] then BuildModeDrawWorldTag(v:GetPos(), language.GetPhrase("beatrun.buildmode.checkpoint"):format(v:GetCPNum()) .. BuildModeSplitText(v), BEATRUN_ACCENT) end
	end

	local spawn = BuildModeFindSpawn()
	if spawn and not BuildModeHidden[spawn] then BuildModeDrawWorldTag(spawn:GetPos(), language.GetPhrase("beatrun.buildmode.spawn"), color_white) end

	for _, v in ipairs(buildmode_placed) do
		if IsValid(v) and v:IsNPC() and not BuildModeHidden[v] and BuildModeEntitySpawnable(v) then
			local noai = v:GetNW2Bool("BRNoAI")
			local pos = v:GetPos()
			pos.z = pos.z + v:OBBMaxs().z + 8

			BuildModeDrawWorldTag(pos, language.GetPhrase(noai and "beatrun.buildmode.tool.aioff" or "beatrun.buildmode.tool.aion"), noai and color_npc_noai or BEATRUN_ACCENT)
		end
	end

	if PlaceStartPos and BuildModeIndex ~= 0 then
		local length = PlaceStartPos:Distance(BuildModePos)
		local text = language.GetPhrase("beatrun.buildmode.length"):format(math.Round(length), string.format("%.1f", length / 52.49))

		if BuildModeIndex == "br_zipline" then
			text = text .. " | " .. language.GetPhrase(input.IsKeyDown(KEY_LSHIFT) and "beatrun.buildmode.zipline.twoway" or "beatrun.buildmode.zipline.oneway")
		end

		BuildModeDrawWorldTag((PlaceStartPos + BuildModePos) * 0.5, text, BEATRUN_ACCENT)
	end
end

local rmbWasDown, rmbPressedAt, rmbPressedAng = false, 0, Angle()
local rmbent, rmbx, rmby

-- The right button turns the camera, a quick click is something else
local function CheckRightClick()
	local down = input.IsMouseDown(MOUSE_RIGHT)

	if down and not rmbWasDown then
		rmbPressedAt = CurTime()
		rmbPressedAng = Angle(camang)
		rmbx, rmby = mousex, mousey
		rmbent = nil

		if not BeatrunUI.IsCursorOverUI() then CloseDermaMenus() end

		if BuildModeIndex == 0 and not flymode and not dragging and not BuildModeGizmoActive() and not BeatrunUI.IsCursorOverUI() then
			-- The cursor still points at the entity, but the camera has already taken the mouse
			camcontrol = false
			rmbent = PickEntity(true)
			camcontrol = true
		end
	elseif not down and rmbWasDown then
		local quick = CurTime() - rmbPressedAt < 0.25
		local turned = math.abs(math.AngleDifference(camang.y, rmbPressedAng.y)) + math.abs(math.AngleDifference(camang.p, rmbPressedAng.p))

		if quick and turned < 3 then
			if PlaceStartPos then
				PlaceStartPos = nil
				PlaceEndPos = nil
				PlaceAxisLock = 0

				surface.PlaySound("buttonclickrelease.wav")
			elseif IsValid(rmbent) then
				input.SetCursorPos(rmbx, rmby)

				BuildModeOpenMenu(rmbent, rmbx, rmby)
			end
		end
	end

	rmbWasDown = down
end

local function CheckOrbit()
	if not input.IsMouseDown(MOUSE_RIGHT) then
		orbitpivot = nil
	elseif not rmbWasDown and input.IsKeyDown(KEY_LALT) and BuildModeIndex == 0 and not flymode and not dragging and not BuildModeGizmoActive() and not BeatrunUI.IsCursorOverUI() then
		orbitpivot = BuildModeSelectionPivot() or CursorTrace().HitPos
	end
end

function BuildModeCommand(ply, ucmd)
	-- The player stays in place, but a dead one needs the buttons to respawn
	if ply:Alive() then
		ucmd:ClearMovement()
		ucmd:ClearButtons()
	end

	if gui.IsGameUIVisible() then return end

	CheckOrbit()

	camcontrol = flymode or input.IsMouseDown(MOUSE_RIGHT)

	local newx, newy = input.GetCursorPos()
	mousemoved = mousex ~= newx or mousey ~= newy
	mousey = newy
	mousex = newx

	gui.EnableScreenClicker(not camcontrol)

	usedown = BuildModeKeyDown("cycle")
	if input.IsMouseDown(MOUSE_LEFT) and not mousedown then pressedui = BeatrunUI.IsCursorOverUI() end

	mousedown = input.IsMouseDown(MOUSE_LEFT)

	CheckRightClick()

	if orbitpivot then return end

	if BuildModeGizmoActive() then
		if input.WasMousePressed(MOUSE_RIGHT) then BuildModeGizmoCancel() end

		return
	end

	if BeatrunUI.IsTyping() then
		if input.WasMousePressed(MOUSE_LEFT) and not BeatrunUI.IsCursorOverUI() then vgui.GetKeyboardFocus():KillFocus() end

		return
	end

	if keytime == CurTime() then return end

	if BeatrunUI.IsCursorOverUI() then
		-- The cursor is over the object list after selecting there
		if BuildModeKeyPressed("delete") and not IsCoursesMenuOpen() then buildmodeinputs.delete() end
		if BuildModeKeyPressed("selectall") then BuildModeSelectListed() end

		keytime = CurTime()

		return
	end

	for id, func in pairs(buildmodeinputs) do
		if BuildModeKeyPressed(id) and not IsCoursesMenuOpen() then
			func()
		end
	end

	for keybind, func in pairs(buildmodeinputsmouse) do
		if input.WasMousePressed(keybind) and not IsCoursesMenuOpen() then
			func()
		end
	end

	keytime = CurTime()
end

-- Esc drops what is in hand first and only then opens the game menu
hook.Add("OnPauseMenuShow", "BuildModeCancel", function()
	if not BuildMode or IsCoursesMenuOpen() or BeatrunUI.IsTyping() then return end

	if dragging or BuildModeGizmoActive() then
		buildmodeinputsmouse[MOUSE_RIGHT]()
	elseif BuildModeIndex ~= 0 then
		BuildModeIndex = 0
		PlaceStartPos = nil
		PlaceEndPos = nil
		PlaceAxisLock = 0

		BuildModeUpdateGhost()
	elseif not table.IsEmpty(buildmode_selected) then
		table.Empty(buildmode_selected)
	else
		return
	end

	return false
end)

net.Receive("BuildMode", function()
	BuildMode = net.ReadBool()

	-- Leaving for a playtest or coming back from it
	local play = net.ReadBool()
	local edit = net.ReadBool()
	local ply = LocalPlayer()

	ply.BuildModePlaying = play and not BuildMode

	if CourseGhost:GetBool() then StopGhostRecording(false, false) end

	if BuildMode then
		if not play then
			campos = ply:EyePos()
			camang = ply:EyeAngles()
			camang.r = 0
			flymode = false

			-- The new position of the player isn't here yet
			if edit and BuildModeHasSpawn() then
				campos = Course_StartPos + Vector(0, 0, 64)
				camang = Angle(0, Course_StartAng, 0)
			end
		end

		hook.Add("Think", "BuildModeCamera", BuildModeCameraThink)
		hook.Add("CalcView", "BuildModeCamera", BuildModeCalcView)
		hook.Add("InputMouseApply", "BuildModeCamera", BuildModeMouse)

		timer.Create("BuildModeCamera", 0.1, 0, function()
			net.Start("BuildMode_Camera", true)
				net.WriteVector(campos)
				net.WriteAngle(camang)
				net.WriteVector(CursorTrace().HitPos)
			net.SendToServer()

			BuildModeSendSelection()
		end)

		hook.Add("PostDrawTranslucentRenderables", "BuildModeGhost", BuildModeGhost)
		hook.Add("PostDrawTranslucentRenderables", "BuildModeSelect", BuildModeSelect)
		hook.Add("PostDrawTranslucentRenderables", "BuildModeGizmo", BuildModeGizmo)
		hook.Add("PlayerBindPress", "BuildModeInput", BuildModeInput)
		hook.Add("StartCommand", "BuildModeCommand", BuildModeCommand)
		hook.Add("HUDPaint", "BuildModeHUDPaint", BuildModeHUDPaint)

		ply:DrawViewModel(false)

		hook.Run("BuildModeState", true, play)
	else
		-- Cancels unfinished moving
		buildmodeinputsmouse[MOUSE_RIGHT]()

		camcontrol = false

		if play then
			LoadCheckpoints()
			BeatrunUI.Notify(language.GetPhrase("beatrun.buildmode.keys.playback"):format(BuildModeKeyText("play")), NOTIFY_HINT, 5)
		end

		if IsValid(BodyAnim) then BodyAnim:SetRenderOrigin(nil) end

		hook.Remove("Think", "BuildModeCamera")
		hook.Remove("CalcView", "BuildModeCamera")
		hook.Remove("InputMouseApply", "BuildModeCamera")
		timer.Remove("BuildModeCamera")

		hook.Remove("PostDrawTranslucentRenderables", "BuildModeGhost")
		hook.Remove("PostDrawTranslucentRenderables", "BuildModeSelect")
		hook.Remove("PostDrawTranslucentRenderables", "BuildModeGizmo")
		hook.Remove("PlayerBindPress", "BuildModeInput")
		hook.Remove("StartCommand", "BuildModeCommand")
		hook.Remove("HUDPaint", "BuildModeHUDPaint")

		SafeRemoveEntity(GhostModel)

		ply:DrawViewModel(true)

		gui.EnableScreenClicker(false)

		CheckpointNumber = 1

		hook.Run("BuildModeState", false, play)
	end
end)
