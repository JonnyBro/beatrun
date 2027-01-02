local inf = math.huge

util.AddNetworkString("BuildMode")
util.AddNetworkString("BuildMode_Place")
util.AddNetworkString("BuildMode_Drag")
util.AddNetworkString("BuildMode_Duplicate")
util.AddNetworkString("BuildMode_Delete")
util.AddNetworkString("BuildMode_Highlight")
util.AddNetworkString("BuildMode_ReadSave")
util.AddNetworkString("BuildMode_Checkpoint")
util.AddNetworkString("BuildMode_ReadCourse")
util.AddNetworkString("BuildMode_SaveCourse")
util.AddNetworkString("BuildMode_Sync")
util.AddNetworkString("Course_Stop")
util.AddNetworkString("BuildMode_Undo")
util.AddNetworkString("BuildMode_Redo")
util.AddNetworkString("BuildMode_Undone")
util.AddNetworkString("BuildMode_Deleted")
util.AddNetworkString("BuildMode_ToggleAI")
util.AddNetworkString("BuildMode_Camera")
util.AddNetworkString("BuildMode_Play")
util.AddNetworkString("BuildMode_Transform")
util.AddNetworkString("BuildMode_Property")
util.AddNetworkString("BuildMode_Selection")
util.AddNetworkString("BuildMode_Taken")
util.AddNetworkString("BuildMode_Placed")
util.AddNetworkString("BuildMode_Invite")
util.AddNetworkString("BuildMode_Autosave")
util.AddNetworkString("BuildMode_EditCourse")
util.AddNetworkString("BuildMode_ObjectList")
util.AddNetworkString("BuildMode_CourseWarnings")
util.AddNetworkString("BuildMode_Rule")

function Course_Sync(ply)
	net.Start("BuildMode_Sync")
		net.WriteFloat(Course_StartPos.x)
		net.WriteFloat(Course_StartPos.y)
		net.WriteFloat(Course_StartPos.z)
		net.WriteFloat(Course_StartAng)
		net.WriteString(Course_Name)
		net.WriteString(Course_ID)
		net.WriteInt(Course_Speed, 11)
		net.WriteDouble(Course_AuthorTime)
		net.WriteString(util.TableToJSON(Course_Rules))
	if ply then net.Send(ply) else net.Broadcast() end
end

-- The status bar compares this with the number of the last edit. After the cleanup's own autosave
local function MarkCourseClean()
	SetGlobal2Int("BRCleanSeq", GetGlobal2Int("BREditSeq"))

	for _, ply in ipairs(player.GetAll()) do ply:SetNW2Float("BRAutosaved", 0) end
end

function Course_Stop(len, ply)
	if ply and not ply:IsSuperAdmin() then return end

	BuildModeAutosave()

	Course_Name = ""
	Course_ID = ""
	Course_Speed = 0
	Course_AuthorTime = 0
	Course_Rules = {}

	Beatrun_ApplyRules()

	for _, plr in ipairs(player.GetAll()) do
		BuildMode_Exit(plr)

		plr.BuildModeUndo = nil
		plr.BuildModeRedo = nil

		Beatrun_StopPractice(plr)
	end

	game.CleanUpMap()

	-- After the last autosave, it still needs the spawn
	Course_StartPos:Zero()
	Course_Sync()

	MarkCourseClean()
end

net.Receive("Course_Stop", Course_Stop)

local function SpawnBuildProp(model, pos, ang, hr)
	local a = ents.Create("prop_physics")
	a:SetModel(model)
	a.hr = hr

	BuildModeCustomPropMat(a)

	a:SetPos(pos)
	a:SetAngles(ang)
	a:Spawn()

	local phys = a:GetPhysicsObject()

	if IsValid(phys) then
		phys:EnableMotion(false)
		phys:Sleep()
	end

	a:PhysicsDestroy()
	a:SetHealth(inf)

	return a
end

-- NPCs stay in place while everyone on the server is building
local held = false

local function SetMotion(ent, enabled)
	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)

		if IsValid(phys) then
			phys:EnableMotion(enabled)
			if enabled then phys:Wake() end
		end
	end
end

local function UpdateFreeze(ent)
	-- Vehicles don't move until someone gets in
	if not ent:IsNPC() then
		if not ent:IsVehicle() or not IsValid(ent:GetDriver()) then SetMotion(ent, false) end

		return
	end

	local frozen = held or ent:GetNW2Bool("BRNoAI")
	local weapon = ent:GetActiveWeapon()

	-- A killed NPC doesn't have it anymore
	if IsValid(weapon) then ent.BRWeaponEntity = weapon end

	-- ai_disabled would affect every NPC on the server
	if frozen then
		ent:AddEFlags(EFL_NO_THINK_FUNCTION)
	else
		ent:RemoveEFlags(EFL_NO_THINK_FUNCTION)
	end

	-- Manhacks, rollermines and turrets are moved by physics even without thinking
	if ent:GetMoveType() == MOVETYPE_VPHYSICS then
		SetMotion(ent, not frozen)
	elseif frozen and not ent.BRMoveType then
		ent.BRMoveType = ent:GetMoveType()
		ent:SetMoveType(MOVETYPE_NONE)
	elseif not frozen and ent.BRMoveType then
		ent:SetMoveType(ent.BRMoveType)
		ent.BRMoveType = nil
	end
end

hook.Add("PlayerEnteredVehicle", "BuildModeUnfreeze", function(ply, vehicle)
	local root = IsValid(vehicle:GetParent()) and vehicle:GetParent() or vehicle

	-- Checkpoint copies are frozen too, but don't have an id
	if BuildModeEntitySpawnable(root) or root == ply.CPVehicleCopy then SetMotion(root, true) end
end)

function BuildModeSetNPCAI(ent, enabled)
	ent:SetNW2Bool("BRNoAI", not enabled)

	UpdateFreeze(ent)
end

local function SetSpawnPose(ent, pos, ang)
	ent:SetNW2Vector("BRSpawnPos", pos)
	ent:SetNW2Angle("BRSpawnAng", ang)
end

local function SpawnSpawnable(id, pos, ang, weapon, noai)
	local kind, name, data = BuildModeSpawnable(id)
	if not kind then return end

	local ent = ents.Create(data.Class)
	if not IsValid(ent) then return end

	local model = BuildModeSpawnableModel(data)

	if kind == "vehicle" then
		ent:SetModel(model)

		for k, v in pairs(data.KeyValues or {}) do ent:SetKeyValue(k, v) end

		ent:SetPos(pos)
		ent:SetAngles(ang)
		ent:Spawn()
		ent:Activate()

		if data.Members then table.Merge(ent, data.Members) end
		if ent.SetVehicleClass then ent:SetVehicleClass(name) end

		ent.VehicleName = name
		ent.VehicleTable = data
		ent.ClassOverride = data.Class
	else
		ang = Angle(0, ang.y, 0)

		if data.Model then ent:SetModel(model) end
		if data.Material then ent:SetMaterial(data.Material) end

		for k, v in pairs(data.KeyValues or {}) do ent:SetKeyValue(k, v) end

		local flags = data.TotalSpawnFlags or bit.bor(SF_NPC_FADE_CORPSE, SF_NPC_ALWAYSTHINK, data.SpawnFlags or 0)
		ent:SetKeyValue("spawnflags", flags)
		ent.SpawnFlags = flags

		if weapon == nil and data.Weapons then weapon = table.Random(data.Weapons) end

		if isstring(weapon) and weapon ~= "" and weapon ~= "none" then
			ent:SetKeyValue("additionalequipment", weapon)
			ent.Equipment = weapon
		end

		ent:SetNW2String("BRWeapon", weapon or "")
		ent:SetPos(pos)
		ent:SetAngles(ang)
		ent:Spawn()
		ent:Activate()

		ent.NPCName = name

		if data.Model and string.lower(ent:GetModel() or "") ~= string.lower(model) then ent:SetModel(model) end
		if data.Skin then ent:SetSkin(data.Skin) end

		if data.Health then
			ent:SetHealth(data.Health)
			ent:SetMaxHealth(data.Health)
		end

		for k, v in pairs(data.BodyGroups or {}) do ent:SetBodygroup(k, v) end

		BuildModeSetNPCAI(ent, not noai)
	end

	ent:SetNW2String("BRSpawnable", id)
	SetSpawnPose(ent, pos, ang)
	UpdateFreeze(ent)

	return ent
end

BuildModeSpawnSpawnable = SpawnSpawnable

local UNDO_LIMIT = 50

local function IsBuildEntity(ent)
	return IsValid(ent) and (ent:GetClass() == "prop_physics" or buildmode_ents[ent:GetClass()] ~= nil or BuildModeEntitySpawnable(ent) ~= nil)
end

local function OtherBuilders(ply)
	local others = {}

	for _, other in ipairs(player.GetAll()) do
		if other ~= ply and other.BuildMode then table.insert(others, other) end
	end

	return others
end

-- Returns another builder who has this entity selected
local function TakenBy(ply, ent)
	for _, other in ipairs(OtherBuilders(ply)) do
		if other.BuildModeSelected and other.BuildModeSelected[ent] then return other end
	end
end

local function CanEdit(ply, ent)
	return IsBuildEntity(ent) and not TakenBy(ply, ent)
end

local function WriteIndexes(list)
	net.WriteUInt(#list, 16)

	for _, ent in ipairs(list) do net.WriteUInt(ent:EntIndex(), 16) end
end

local function SendSelection(ply, to)
	if istable(to) and #to == 0 then return end

	local selected = {}

	for ent, _ in pairs(ply.BuildModeSelected or {}) do
		if IsValid(ent) then table.insert(selected, ent) end
	end

	net.Start("BuildMode_Selection")
		net.WriteUInt(ply:UserID(), 16)
		net.WriteString(ply:Nick())
		net.WriteBool(ply.BuildMode)
		WriteIndexes(selected)
	net.Send(to)
end

net.Receive("BuildMode_Selection", function(len, ply)
	if not ply.BuildMode then return end

	local taken, owner = {}, nil
	ply.BuildModeSelected = {}

	for _ = 1, net.ReadUInt(16) do
		local ent = Entity(net.ReadUInt(16))

		if IsBuildEntity(ent) then
			local other = TakenBy(ply, ent)

			if other then
				owner = other
				table.insert(taken, ent)
			else
				ply.BuildModeSelected[ent] = true
			end
		end
	end

	if owner then
		net.Start("BuildMode_Taken")
			net.WriteString(owner:Nick())
			WriteIndexes(taken)
		net.Send(ply)
	end

	SendSelection(ply, OtherBuilders(ply))
end)

local function LeaveBuilders(ply)
	ply.BuildMode = false
	ply.BuildModeSelected = nil

	SendSelection(ply, OtherBuilders(ply))
end

hook.Add("PlayerDisconnected", "BuildModePartners", function(ply)
	if ply.BuildMode then LeaveBuilders(ply) end
end)

local function PlacedEntities()
	local placed = {}

	for _, ent in ipairs(ents.GetAll()) do
		if IsBuildEntity(ent) and not ent:CreatedByMap() and not ent:GetNW2Bool("BRProtected") then table.insert(placed, ent) end
	end

	return placed
end

local function JoinBuilders(ply)
	local others = OtherBuilders(ply)

	ply.BuildModeSelected = {}

	SendSelection(ply, others)

	for _, other in ipairs(others) do SendSelection(other, ply) end

	-- The client skips entities that existed before it joined, some of them are map props
	net.Start("BuildMode_Placed")
		WriteIndexes(PlacedEntities())
	net.Send(ply)
end

local REVERT_OP = {
	create = "delete",
	remove = "restore",
	move = "setpos",
	highlight = "togglehr",
	ai = "toggleai",
	property = "setproperty"
}

local editseq = 0

local function RaiseEdits()
	editseq = editseq + 1

	SetGlobal2Int("BREditSeq", editseq)
end

-- Players start at Course_StartPos, the entity is only for the builders
local function UpdateSpawn()
	local ent = BuildModeFindSpawn()
	local pos = ent and ent:GetPos() or Vector()
	local ang = ent and ent:GetAngles().y or Course_StartAng

	-- Zeros mean that there is no spawn
	if ent and pos == vector_origin then pos.z = 1 end

	-- The engine can change 270 to -90, that would give the course a new ID
	if pos == Course_StartPos and math.abs(math.AngleDifference(ang, Course_StartAng)) < 0.01 then return end

	Course_StartPos:Set(pos)
	Course_StartAng = ang

	Course_Sync()
end

-- Remembers who changed the entities last, so an undo doesn't revert someone else's work
local function StampAction(ply, action)
	RaiseEdits()
	action.seq = editseq

	-- The edit itself can come after this
	timer.Simple(0, UpdateSpawn)

	for _, item in ipairs(action.ents or action.items or { action.ent }) do
		local ent = istable(item) and (item.source or item.ent) or item

		if IsValid(ent) then
			ent.BuildModeEdits = ent.BuildModeEdits or {}
			ent.BuildModeEdits[ply:UserID()] = editseq

			if istable(item) then item.edits = ent.BuildModeEdits end
		end
	end
end

local function PushUndo(ply, action)
	StampAction(ply, action)

	ply.BuildModeUndo = ply.BuildModeUndo or {}
	ply.BuildModeRedo = {}

	action.label = action.kind
	action.op = REVERT_OP[action.kind]

	table.insert(ply.BuildModeUndo, action)

	if #ply.BuildModeUndo > UNDO_LIMIT then table.remove(ply.BuildModeUndo, 1) end

	return action.seq
end

local function Resolve(ply, ent)
	local remap = ply.BuildModeRemap
	local guard = 0

	while not IsValid(ent) and remap and remap[ent] and guard < UNDO_LIMIT do
		ent = remap[ent]
		guard = guard + 1
	end

	return ent
end

local function EditedByOthers(ply, action, edits)
	for id, seq in pairs(edits or {}) do
		if id ~= ply:UserID() and seq > action.seq then return true end
	end

	return false
end

-- Returns nothing if another builder has the entity or changed it after this action
local function ResolveOwn(ply, action, ent)
	ent = Resolve(ply, ent)
	if not IsValid(ent) or TakenBy(ply, ent) or EditedByOthers(ply, action, ent.BuildModeEdits) then return end

	return ent
end

local function SnapshotEntity(ent)
	local spawnable = BuildModeEntitySpawnable(ent)

	if spawnable then
		return {
			source = ent,
			spawnable = spawnable,
			pos = ent:GetNW2Vector("BRSpawnPos", ent:GetPos()),
			ang = ent:GetNW2Angle("BRSpawnAng", ent:GetAngles()),
			weapon = ent:GetNW2String("BRWeapon"),
			noai = ent:GetNW2Bool("BRNoAI")
		}
	end

	local class = ent:GetClass()
	local snap = {
		source = ent,
		class = class,
		ent = class,
		model = ent:GetModel(),
		pos = ent:GetPos(),
		ang = ent:GetAngles(),
		hr = ent.hr
	}

	if class == "tt_cp" then snap.cpnum, snap.tall, snap.ring = ent:GetCPNum(), ent:GetTall(), ent:GetRing() end
	if entsavefunc[class] then entsavefunc[class](ent, snap) end

	return snap
end

local function RestoreEntity(snap)
	if snap.spawnable then return SpawnSpawnable(snap.spawnable, snap.pos, snap.ang, snap.weapon, snap.noai) end
	if snap.class == "prop_physics" then return SpawnBuildProp(snap.model, snap.pos, snap.ang, snap.hr) end

	local a = ents.Create(snap.class)
	if not IsValid(a) then return end

	if snap.class == "tt_cp" then
		a:SetPos(snap.pos)
		a:SetAngles(snap.ang)
		a:SetCPNum(snap.cpnum or 1)
		a:SetTall(snap.tall)
		a:SetRing(snap.ring)
		a:Spawn()

		return a
	end

	local dontsetpos = entreadfunc[snap.class] and entreadfunc[snap.class](a, snap)

	if not dontsetpos then
		a:SetPos(snap.pos)
		a:SetAngles(snap.ang)
	end

	a:Spawn()

	return a
end

local function EntityPose(ent)
	return {
		ent = ent,
		pos = ent:GetPos(),
		ang = ent:GetAngles(),
		-- A laser has only the end, and finds it by itself
		endpos = ent.GetStartPos and ent:GetEndPos() or nil
	}
end

local function SetEntityPose(ent, pos, ang, endpos)
	if ent:IsNPC() or ent:GetClass() == "br_spawn" then ang = Angle(0, ang.y, 0) end

	ent:SetPos(pos)
	ent:SetAngles(ang)

	-- Ziplines and ropes build their box from these two points
	if endpos then
		ent:SetStartPos(pos)
		ent:SetEndPos(endpos)
		ent:Initialize()
	end

	if BuildModeEntitySpawnable(ent) then SetSpawnPose(ent, pos, ang) end
end

local killed = {}

hook.Add("OnNPCKilled", "BuildModeKilled", function(npc)
	if not BuildModeEntitySpawnable(npc) then return end

	local snap = SnapshotEntity(npc)
	snap.edits = npc.BuildModeEdits
	snap.dropped = npc.BRWeaponEntity

	table.insert(killed, snap)

	-- The body can stay for a while, it's not a part of the course anymore
	npc:SetNW2String("BRSpawnable", "")
	RaiseEdits()
end)

hook.Add("PostCleanupMap", "BuildModeKilled", function() killed = {} end)

local function RestoreKilled()
	if #killed == 0 then return end

	for _, snap in ipairs(killed) do
		-- Unless a player has picked it up
		if IsValid(snap.dropped) and not IsValid(snap.dropped:GetOwner()) then snap.dropped:Remove() end

		local ent = RestoreEntity(snap)

		if IsValid(ent) then
			ent.BuildModeEdits = snap.edits

			-- So undo still finds it
			for _, ply in ipairs(player.GetAll()) do
				ply.BuildModeRemap = ply.BuildModeRemap or {}
				ply.BuildModeRemap[snap.source] = ent
			end
		end
	end

	killed = {}
	RaiseEdits()
end

local function ReturnToSpawn()
	for _, ent in ipairs(ents.GetAll()) do
		if not BuildModeEntitySpawnable(ent) or ent:IsVehicle() and IsValid(ent:GetDriver()) then continue end

		SetEntityPose(ent, ent:GetNW2Vector("BRSpawnPos", ent:GetPos()), ent:GetNW2Angle("BRSpawnAng", ent:GetAngles()))
		ent:SetLocalVelocity(vector_origin)

		if ent:IsNPC() then
			ent:SetHealth(math.max(ent:GetMaxHealth(), ent:Health()))
			ent:ClearEnemyMemory()
			ent:ClearSchedule()
		end

		UpdateFreeze(ent)
	end
end

local function UpdateHeld()
	local building, playing = false, false

	for _, ply in ipairs(player.GetAll()) do
		if ply.BuildMode then building = true else playing = true end
	end

	if held == (building and not playing) then return end

	held = not held

	if held then return ReturnToSpawn() end

	for _, ent in ipairs(ents.GetAll()) do
		if BuildModeEntitySpawnable(ent) then UpdateFreeze(ent) end
	end
end

-- Players also join and leave
timer.Create("BuildModeHeld", 1, 0, UpdateHeld)

-- A run from the start. The living ones are left alone if someone else is running too
function BuildModeRestartSpawnables(ply)
	timer.Simple(0, function()
		if not IsValid(ply) or ply.BuildMode then return end

		RestoreKilled()

		for _, other in ipairs(player.GetAll()) do
			if other ~= ply and not other.BuildMode then return end
		end

		ReturnToSpawn()
	end)
end

local function SortedCheckpoints()
	local cps = ents.FindByClass("tt_cp")

	table.sort(cps, function(a, b) return a:GetCPNum() < b:GetCPNum() end)

	return cps
end

-- The checkpoint every running player goes to. Nobody has passed anything before the first one, so it's always the first
local function RunTargets()
	local cps = SortedCheckpoints()
	local targets = {}

	for _, ply in ipairs(player.GetAll()) do
		local num = ply:GetNW2Int("CPNum", 1)
		if ply.BuildMode or num <= 1 then continue end

		targets[ply] = NULL

		for _, cp in ipairs(cps) do
			if cp:GetCPNum() >= num then
				targets[ply] = cp

				break
			end
		end
	end

	return targets
end

-- Numbers them from 1 without gaps, with num the others shift to make room for ent.
-- Players in the middle of a run keep their next checkpoint, or they would wait for a wrong number
local function OrderCheckpoints(ent, num, targets)
	targets = targets or RunTargets()

	local cps = SortedCheckpoints()

	if ent then
		table.RemoveByValue(cps, ent)
		table.insert(cps, math.Clamp(math.floor(num), 1, #cps + 1), ent)
	end

	for i, cp in ipairs(cps) do
		if cp:GetCPNum() ~= i then
			cp:SetCPNum(i)
			RaiseEdits()
		end
	end

	for ply, cp in pairs(targets) do
		if not IsValid(ply) then continue end

		-- Without a target the finish was deleted, a new one will get this number
		local target = IsValid(cp) and cp:GetCPNum() or #cps + 1

		if ply:GetNW2Int("CPNum", 1) ~= target then
			ply:SetNW2Int("CPNum", target)
			ply:SendLua("CheckpointNumber = " .. target)
		end
	end
end

local function RenumberCheckpoints(targets)
	OrderCheckpoints(nil, nil, targets)
	LoadCheckpoints()
end

-- get returns nil if the entity doesn't have the property
local PROPERTIES = {
	length = {
		get = function(ent)
			if ent.GetLadderHeight then return ent:GetLadderHeight() + 75 end
			if ent.GetBalanceLength then return ent:GetBalanceLength() end
		end,
		set = function(ent, value)
			if ent.GetLadderHeight then
				ent:LadderHeightExact(math.Clamp(value, 76, 16384) - 75)
			else
				ent:BalanceLengthExact(math.Clamp(value, 16, 16384))
			end
		end
	},
	twoway = {
		get = function(ent)
			if ent.GetTwoWay then return ent:GetTwoWay() and 1 or 0 end
		end,
		set = function(ent, value) ent:SetTwoWay(value ~= 0) end
	},
	power = {
		get = function(ent)
			if ent:GetClass() == "br_jumppad" then return ent:GetPower() end
		end,
		set = function(ent, value) ent:SetPower(math.Clamp(value, JUMPPAD_MIN_POWER, JUMPPAD_MAX_POWER)) end
	},
	tall = {
		get = function(ent)
			if ent.GetCPNum then return ent:GetTall() and 1 or 0 end
		end,
		set = function(ent, value) ent:SetTall(value ~= 0) end
	},
	ring = {
		get = function(ent)
			if ent.GetCPNum then return ent:GetRing() and 1 or 0 end
		end,
		set = function(ent, value) ent:SetRing(value ~= 0) end
	},
	cpnum = {
		get = function(ent)
			if ent.GetCPNum then return ent:GetCPNum() end
		end,
		set = function(ent, value) OrderCheckpoints(ent, value) end
	}
}

local function ApplyOperation(ply, action)
	local targets = action.op == "restore" and RunTargets() or nil
	local inverse = { label = action.label }
	local count = 0

	if action.op == "delete" then
		inverse.op = "restore"
		inverse.items = {}

		for _, ent in ipairs(action.ents) do
			ent = ResolveOwn(ply, action, ent)

			if IsBuildEntity(ent) then
				table.insert(inverse.items, SnapshotEntity(ent))

				ent:Remove()
				count = count + 1
			end
		end
	elseif action.op == "restore" then
		inverse.op = "delete"
		inverse.ents = {}

		ply.BuildModeRemap = ply.BuildModeRemap or {}

		table.sort(action.items, function(a, b) return (a.cpnum or 0) < (b.cpnum or 0) end)

		for _, snap in ipairs(action.items) do
			-- Another builder has placed a new one
			if snap.class == "br_spawn" and BuildModeFindSpawn() then continue end

			if snap.cpnum then
				local cps = ents.FindByClass("tt_cp")
				local taken = false

				for _, cp in ipairs(cps) do taken = taken or cp:GetCPNum() == snap.cpnum end

				-- The gap was closed after deleting it
				if taken then
					for _, cp in ipairs(cps) do
						if cp:GetCPNum() >= snap.cpnum then cp:SetCPNum(cp:GetCPNum() + 1) end
					end
				end
			end

			local ent = RestoreEntity(snap)

			if IsValid(ent) then
				table.insert(inverse.ents, ent)

				ent.BuildModeEdits = snap.edits
				ply.BuildModeRemap[snap.source] = ent
				count = count + 1
			end
		end
	elseif action.op == "setpos" then
		inverse.op = "setpos"
		inverse.items = {}

		for _, item in ipairs(action.items) do
			local ent = ResolveOwn(ply, action, item.ent)

			if IsValid(ent) then
				table.insert(inverse.items, EntityPose(ent))

				SetEntityPose(ent, item.pos, item.ang, item.endpos)

				count = count + 1
			end
		end
	elseif action.op == "setproperty" then
		inverse.op = "setproperty"
		inverse.name = action.name

		local ent = ResolveOwn(ply, action, action.ent)

		if IsValid(ent) then
			local property = PROPERTIES[action.name]

			inverse.ent = ent
			inverse.value = property.get(ent)

			property.set(ent, action.value)
			count = 1
		end
	elseif action.op == "toggleai" then
		inverse.op = "toggleai"
		inverse.ents = {}

		for _, ent in ipairs(action.ents) do
			ent = ResolveOwn(ply, action, ent)

			if IsValid(ent) and ent:IsNPC() then
				BuildModeSetNPCAI(ent, ent:GetNW2Bool("BRNoAI"))
				table.insert(inverse.ents, ent)
				count = count + 1
			end
		end
	elseif action.op == "togglehr" then
		inverse.op = "togglehr"
		inverse.ents = {}

		for _, ent in ipairs(action.ents) do
			ent = ResolveOwn(ply, action, ent)

			if IsValid(ent) then
				ent.hr = not ent.hr

				BuildModeCustomPropMat(ent)
				table.insert(inverse.ents, ent)
				count = count + 1
			end
		end
	end

	-- Removed entities are gone only in the next tick
	timer.Simple(0, function() RenumberCheckpoints(targets) end)

	return inverse, count
end

-- seq picks one action, no matter what was done after it. 0 is the last one
local function StepHistory(ply, from, to, isRedo, seq)
	if not ply.BuildMode then return end

	local history = ply[from] or {}
	local index = #history

	if seq ~= 0 then
		while index > 0 and history[index].seq ~= seq do index = index - 1 end
	end

	local action = index > 0 and table.remove(history, index)
	local count, skipped = 0, 0

	if action then
		local inverse
		inverse, count = ApplyOperation(ply, action)
		skipped = #(action.ents or action.items or { action.ent or true }) - count

		if count > 0 then
			StampAction(ply, inverse)

			ply[to] = ply[to] or {}
			table.insert(ply[to], inverse)

			if #ply[to] > UNDO_LIMIT then table.remove(ply[to], 1) end
		end
	end

	net.Start("BuildMode_Undone")
		net.WriteString(action and action.label or "")
		net.WriteUInt(count, 16)
		net.WriteUInt(skipped, 16)
		net.WriteBool(isRedo)
	net.Send(ply)
end

net.Receive("BuildMode_Undo", function(len, ply) StepHistory(ply, "BuildModeUndo", "BuildModeRedo", false, net.ReadUInt(32)) end)

-- The spawn menu puts things in front of the player, not the camera
local function MoveToCamera(ply, ent)
	local pos = ply.BuildModeCam
	if not pos then return end

	local tr = util.TraceLine({
		start = pos,
		endpos = pos + ply.BuildModeCamAng:Forward() * 2048,
		filter = { ply, ent }
	})

	local ang = ent:GetAngles()
	ang.y = ang.y + ply.BuildModeCamAng.y - ply:EyeAngles().y

	ent:SetAngles(ang)
	ent:SetPos(tr.HitPos)
	ent:SetPos(tr.HitPos * 2 - ent:NearestPoint(tr.HitPos - tr.HitNormal * 512))
end

hook.Add("PlayerSpawnedSENT", "BuildModeSpawnMenuSENTs", function(ply, ent)
	if ply.BuildMode and IsValid(ent) then MoveToCamera(ply, ent) end
end)

hook.Add("PlayerSpawnedProp", "BuildModeSpawnMenuProps", function(ply, model, ent)
	if not ply.BuildMode or not IsValid(ent) then return end

	MoveToCamera(ply, ent)

	local phys = ent:GetPhysicsObject()

	if IsValid(phys) then
		phys:EnableMotion(false)
		phys:Sleep()
	end

	PushUndo(ply, { kind = "create", ents = { ent } })
end)

net.Receive("BuildMode_Redo", function(len, ply) StepHistory(ply, "BuildModeRedo", "BuildModeUndo", true, 0) end)

local function TagSpawnMenuEntity(ply, ent, id)
	if not ply.BuildMode or not IsValid(ent) or not BuildModeSpawnable(id) then return end

	ent:SetNW2String("BRSpawnable", id)
	if ent:IsNPC() then
		ent:SetNW2String("BRWeapon", ent.Equipment or "")
		BuildModeSetNPCAI(ent, false)
	end

	MoveToCamera(ply, ent)
	SetSpawnPose(ent, ent:GetPos(), ent:GetAngles())
	UpdateFreeze(ent)

	PushUndo(ply, { kind = "create", ents = { ent } })
end

hook.Add("PlayerSpawnedVehicle", "BuildModeSpawnMenuVehicles", function(ply, ent)
	TagSpawnMenuEntity(ply, ent, "vehicle:" .. tostring(ent.VehicleName))
end)

hook.Add("PlayerSpawnedNPC", "BuildModeSpawnMenuNPCs", function(ply, ent)
	TagSpawnMenuEntity(ply, ent, "npc:" .. tostring(ent.NPCName or ent:GetClass()))
end)

local function CanBuild(ply)
	return ply.BuildMode or ply:IsSuperAdmin() or ply.BuildModePerm
end

local loadedcourse

-- An unchanged course is saved with the same content: rebuilt from the entities it would get a new ID
local function EncodeSave(save)
	local unchanged = loadedcourse and loadedcourse.id == Course_ID and loadedcourse.speed == save.speed and GetGlobal2Int("BRCleanSeq") == editseq

	save.map = game.GetMap()
	save.mapversion = game.GetMapVersion()
	save.authortime = unchanged and loadedcourse.authortime or nil
	save.addons = unchanged and loadedcourse.addons or nil

	return Beatrun_EncodeCourse(save, unchanged and loadedcourse.inner or nil)
end

-- Every builder keeps the copies on their own computer
function BuildModeAutosave(players)
	local pending = {}

	for _, ply in ipairs(players or player.GetAll()) do
		if (ply.BuildMode or ply.BuildModePlaying) and CanBuild(ply) and ply.BuildModeAutosaved ~= editseq then table.insert(pending, ply) end
	end

	if #pending == 0 then return end

	local save = CourseData(Course_Name ~= "" and Course_Name or nil, Course_Speed)
	if #save.props + #save.cps + #save.entities + #save.spawnables == 0 then return end

	local data = util.Compress(EncodeSave(save))

	for _, ply in ipairs(pending) do
		ply.BuildModeAutosaved = editseq
		ply:SetNW2Float("BRAutosaved", CurTime())

		Beatrun_SendCourseChunks("BuildMode_Autosave", data, ply)
	end
end

timer.Create("BuildModeAutosave", 180, 0, function() BuildModeAutosave() end)

hook.Add("PreCleanupMap", "BuildModeAutosave", function() BuildModeAutosave() end)

-- With play it's a playtest and the player comes back to the same camera, with edit the camera starts at the course spawn
function BuildMode_Toggle(ply, play, edit)
	if not CanBuild(ply) then return end

	local wasplaying = ply.BuildModePlaying

	if not ply.BuildMode then RestoreKilled() end
	if ply.BuildMode and not play then BuildModeAutosave({ ply }) end
	if not ply.BuildMode and not wasplaying then ply.BuildModeAutosaved = editseq end

	ply.BuildMode = not ply.BuildMode
	ply.BuildModePlaying = play and not ply.BuildMode
	ply.BuildModeCam = nil
	ply:SetNoTarget(ply.BuildMode)

	if ply.BuildMode then
		if ply:InVehicle() then ply:ExitVehicle() end

		-- Otherwise the rest of the course counts as a full run after leaving
		if Beatrun_GetPractice(ply) > 0 then ply:SetNW2Int("CPNum", -1) end

		Beatrun_StopPractice(ply)

		ply:ResetParkourState()
		ply:SetLocalVelocity(vector_origin)
		ply:SetMoveType(MOVETYPE_NOCLIP)
	else
		ply:SetMoveType(MOVETYPE_WALK)
		CheckpointNumber = 1
	end

	net.Start("BuildMode")
		net.WriteBool(ply.BuildMode)
		net.WriteBool(ply.BuildModePlaying or ply.BuildMode and wasplaying or false)
		net.WriteBool(edit or false)
	net.Send(ply)

	if ply.BuildMode then JoinBuilders(ply) else LeaveBuilders(ply) end

	UpdateHeld()
end

-- Unlike BuildMode_Toggle, it doesn't go back to the editor from a playtest
function BuildMode_Exit(ply)
	if ply.BuildMode then return BuildMode_Toggle(ply) end
	if not ply.BuildModePlaying then return end

	BuildModeAutosave({ ply })

	ply.BuildModePlaying = nil
	ply:SetNW2Int("CPNum", -1)

	net.Start("BuildMode")
		net.WriteBool(false)
		net.WriteBool(false)
		net.WriteBool(false)
	net.Send(ply)
end

function BuildMode_SetPerm(ply, allowed)
	local changed = ply:GetNW2Bool("BRCanBuild") ~= allowed

	-- Before the access is gone, the last autosave needs it
	if not allowed and not ply:IsSuperAdmin() then BuildMode_Exit(ply) end

	ply.BuildModePerm = allowed
	ply:SetNW2Bool("BRCanBuild", allowed)

	if ply:IsSuperAdmin() then return end

	if changed then
		BeatrunNotify(ply, "#beatrun.buildmode.invite." .. (allowed and "granted" or "revoked"), NOTIFY_HINT, 8)
	end
end

net.Receive("BuildMode_Invite", function(len, ply)
	if not ply:IsSuperAdmin() then return end

	local target = net.ReadEntity()
	if not IsValid(target) or not target:IsPlayer() then return end

	BuildMode_SetPerm(target, net.ReadBool())
end)

net.Receive("BuildMode_Camera", function(len, ply)
	if not ply.BuildMode then return end

	ply.BuildModeCam = net.ReadVector()
	ply.BuildModeCamAng = net.ReadAngle()

	local others = OtherBuilders(ply)
	if #others == 0 then return end

	net.Start("BuildMode_Camera", true)
		net.WriteUInt(ply:UserID(), 16)
		net.WriteVector(ply.BuildModeCam)
		net.WriteAngle(ply.BuildModeCamAng)
		net.WriteVector(net.ReadVector())
	net.Send(others)
end)

-- Without this far entities don't reach the builder
hook.Add("SetupPlayerVisibility", "BuildModeCamera", function(ply)
	if ply.BuildModeCam then AddOriginToPVS(ply.BuildModeCam) end
end)

hook.Add("EntityTakeDamage", "BuildModeGod", function(ent)
	if ent:IsPlayer() and ent.BuildMode then return true end
end)

net.Receive("BuildMode_Play", function(len, ply)
	if not ply.BuildMode then
		if ply.BuildModePlaying then BuildMode_Toggle(ply) end

		return
	end

	UpdateSpawn()

	RenumberCheckpoints()

	BuildMode_Toggle(ply, true)

	ply:SetNW2Int("CPNum", 1)
	ply:Spawn()
end)

concommand.Add("beatrun_buildmode", function(ply, cmd, args)
	BuildMode_Toggle(ply)
end)

net.Receive("BuildMode_Place", function(len, ply)
	if not ply.BuildMode then return end

	local prop = net.ReadUInt(16)
	local custommodel, spawnable

	if prop == 65535 then
		prop = net.ReadString()
	elseif prop == 65534 then
		custommodel = net.ReadString()
	elseif prop == 65533 then
		spawnable = net.ReadString()
	end

	local x = net.ReadFloat()
	local y = net.ReadFloat()
	local z = net.ReadFloat()
	local ang = net.ReadAngle()
	local vec = Vector(x, y, z)
	local vecextra = net.ReadVector()

	local a

	if spawnable then
		local kind, _, data = BuildModeSpawnable(spawnable)
		if not kind or (data.AdminOnly and not ply:IsAdmin()) then return end

		a = SpawnSpawnable(spawnable, vec, ang, nil, net.ReadBool())
		if not IsValid(a) then return end
	elseif custommodel then
		if not BuildModeIsValidModelPath(custommodel) then return end

		a = SpawnBuildProp(custommodel, vec, ang)
	elseif not isstring(prop) then
		if not buildmode_props[prop] then return end

		a = SpawnBuildProp(buildmode_props[prop], vec, ang)
	else
		if not buildmode_ents[prop] then return end

		if prop == "br_spawn" then
			ang = Angle(0, ang.y, 0)

			local spawn = BuildModeFindSpawn()

			-- There can be only one, so it moves
			if spawn then
				if not CanEdit(ply, spawn) then return end

				PushUndo(ply, { kind = "move", items = { EntityPose(spawn) } })
				SetEntityPose(spawn, vec, ang)

				return
			end
		end

		a = ents.Create(prop)
		local prespawn = entplacefunc_prespawn[prop]

		a:SetPos(vec)
		a:SetAngles(ang)

		if prespawn and entplacefunc[prop] then
			entplacefunc[prop](a, vecextra, vec)
		end

		a:Spawn()

		if not prespawn and entplacefunc[prop] then
			entplacefunc[prop](a, vecextra, vec)
		end
	end

	PushUndo(ply, { kind = "create", ents = { a } })
end)

local function CopyEntities(list)
	local created = {}

	LoadCheckpoints()

	local cpnum = table.maxn(Checkpoints)

	for _, v in pairs(list) do
		if not IsBuildEntity(v) or v:GetClass() == "br_spawn" then continue end

		local snap = SnapshotEntity(v)
		snap.pos = v:GetPos()
		snap.ang = v:GetAngles()

		if snap.cpnum then
			cpnum = cpnum + 1
			snap.cpnum = cpnum
		end

		local ent = RestoreEntity(snap)
		if IsValid(ent) then table.insert(created, ent) end
	end

	LoadCheckpoints()

	return created
end

-- The client selects the copies when it gets them
local function SendCopies(ply, created)
	if #created == 0 then return end

	PushUndo(ply, { kind = "create", ents = created })

	net.Start("BuildMode_Duplicate")
		WriteIndexes(created)
	net.Send(ply)
end

net.Receive("BuildMode_Duplicate", function(len, ply)
	if not ply.BuildMode then return end

	SendCopies(ply, CopyEntities(table.Add(net.ReadTable(), net.ReadTable())))
end)

net.Receive("BuildMode_Delete", function(len, ply)
	if not ply.BuildMode then return end

	local selected = net.ReadTable()
	local removed = {}

	for _, v in pairs(selected) do
		if CanEdit(ply, v) then
			table.insert(removed, SnapshotEntity(v))

			v:Remove()
		end
	end

	if #removed == 0 then return end

	timer.Simple(0, RenumberCheckpoints)

	net.Start("BuildMode_Deleted")
		net.WriteUInt(PushUndo(ply, { kind = "remove", items = removed }), 32)
		net.WriteUInt(#removed, 16)
	net.Send(ply)
end)

net.Receive("BuildMode_Rule", function(len, ply)
	if not ply.BuildMode then return end

	local id = net.ReadString()
	local value

	if net.ReadBool() then
		local number = net.ReadFloat()
		local valid = Beatrun_ValidateRules({ [id] = number })[id]

		if valid == nil then valid = Beatrun_ValidateRules({ [id] = number ~= 0 })[id] end
		if valid == nil then return end

		value = valid
	end

	if Course_Rules[id] == value then return end

	Course_Rules[id] = value

	RaiseEdits()
	Beatrun_ApplyRules()
	Course_Sync()
end)

net.Receive("BuildMode_Highlight", function(len, ply)
	if not ply.BuildMode then return end

	local selected = net.ReadTable()
	local changed = {}

	for _, v in pairs(selected) do
		if CanEdit(ply, v) and v:GetClass() == "prop_physics" then
			v.hr = not v.hr

			BuildModeCustomPropMat(v)
			table.insert(changed, v)
		end
	end

	if #changed > 0 then PushUndo(ply, { kind = "highlight", ents = changed }) end
end)

net.Receive("BuildMode_ToggleAI", function(len, ply)
	if not ply.BuildMode then return end

	local changed = {}

	for _, v in pairs(net.ReadTable()) do
		if CanEdit(ply, v) and v:IsNPC() then
			BuildModeSetNPCAI(v, v:GetNW2Bool("BRNoAI"))
			table.insert(changed, v)
		end
	end

	if #changed > 0 then PushUndo(ply, { kind = "ai", ents = changed }) end
end)

net.Receive("BuildMode_ReadSave", function(len, ply)
	if not ply.BuildMode then return end

	local compressed = Beatrun_ReadCourseChunk(ply)
	if not compressed then return end

	local props = Beatrun_ParseCourse(util.Decompress(compressed, COURSE_MAX_SIZE))
	if not props then return end

	-- Checked like a course that has only blocks
	local save, err = Beatrun_ValidateCourse({ props = props, pos = vector_origin })
	if not save then return print("[BR] Saved build rejected: " .. err) end

	local origin = ply.BuildModeCam or ply:EyePos()
	local created = {}

	for _, v in ipairs(save.props) do
		table.insert(created, SpawnBuildProp(v.model, v.pos + origin, v.ang))
	end

	if #created > 0 then PushUndo(ply, { kind = "create", ents = created }) end
end)

net.Receive("BuildMode_Checkpoint", function(len, ply)
	if not ply.BuildMode then return end

	local x = net.ReadFloat()
	local y = net.ReadFloat()
	local z = net.ReadFloat()
	local ang = net.ReadAngle()

	LoadCheckpoints()

	local a = ents.Create("tt_cp")
	a:SetPos(Vector(x, y, z))
	a:SetAngles(ang)
	a:SetCPNum(table.maxn(Checkpoints) + 1)
	a:SetRing(net.ReadBool())
	a:Spawn()

	LoadCheckpoints()

	PushUndo(ply, { kind = "create", ents = { a } })
end)

local mapmins, mapmaxs

-- Outside the map entities stop reaching the client and can't be selected anymore
local function IsOutsideMap(value, axis)
	if not mapmins then
		mapmins, mapmaxs = game.GetWorld():GetModelBounds()

		if not mapmins or mapmins:DistToSqr(mapmaxs) < 1 then
			mapmins, mapmaxs = Vector(-16384, -16384, -16384), Vector(16384, 16384, 16384)
		end
	end

	-- Written like this to catch NaN too
	return not (value >= mapmins[axis] and value <= mapmaxs[axis])
end

local function IsPosOutsideMap(pos)
	return IsOutsideMap(pos.x, 1) or IsOutsideMap(pos.y, 2) or IsOutsideMap(pos.z, 3)
end

local function NotifyOutsideMap(ply) BeatrunNotify(ply, "#beatrun.buildmode.outsidemap", NOTIFY_ERROR, 4) end

net.Receive("BuildMode_EditCourse", function(len, ply) ply.BuildModeEditCourse = net.ReadBool() end)

function Beatrun_ReadCourseNet(len, ply)
	if not ply:IsSuperAdmin() then return end

	local compressed = Beatrun_ReadCourseChunk(ply)
	if not compressed then return end

	local edit = ply.BuildModeEditCourse
	ply.BuildModeEditCourse = nil

	local data = util.Decompress(compressed, COURSE_MAX_SIZE)

	if not data then return print("[BR] Error while loading a course") end

	local builders = OtherBuilders(ply)
	local success, err = Beatrun_ReadCourse(data)

	if success then
		if loadedcourse.mapchanged then BeatrunNotify(ply, "#beatrun.coursesmenu.notification.mapchanged", NOTIFY_HINT, 8) end

		if edit then
			table.insert(builders, ply)

			for _, builder in ipairs(builders) do BuildMode_Toggle(builder, false, true) end
		end

		return
	end

	print("[BR] Course rejected: " .. err)
	ply:ChatPrint("Couldn't load the course: " .. err)
end

-- Returns true or false and the reason
function Beatrun_ReadCourse(data, id)
	if Beatrun_GetGamemode() then return false, "stop the current gamemode first" end
	if not isstring(data) then return false, "no data" end

	local decompress = util.Decompress(data, COURSE_MAX_SIZE) or data
	local raw, courseid = Beatrun_DecodeCourse(decompress)
	if not raw then return false, courseid end

	id = id or courseid

	local course, err = Beatrun_ValidateCourse(raw)
	if not course then return false, err end

	if course.dropped > 0 then print(string.format("[BR] Course %s: skipped %d invalid elements", id, course.dropped)) end

	BuildModeAutosave()

	-- The course starts for everyone
	for _, ply in ipairs(player.GetAll()) do
		BuildMode_Exit(ply)
	end

	game.CleanUpMap()

	local cp, pos, ang, name, entities, speed, spawnables = course.cps, course.pos, course.ang, course.name, course.entities, course.speed, course.spawnables

	for _, v in ipairs(course.props) do
		local a = ents.Create("prop_physics")
		a.hr = v.hr

		a:SetModel(v.model)

		BuildModeCustomPropMat(a)

		a:SetPos(v.pos)
		a:SetAngles(v.ang)
		a:Spawn()

		local phys = a:GetPhysicsObject()

		if IsValid(phys) then
			phys:EnableMotion(false)
			phys:Sleep()
		end

		a:PhysicsDestroy()
		a:SetHealth(inf)
	end

	for i, v in ipairs(cp) do
		local a = ents.Create("tt_cp")
		a:SetPos(v.pos)
		a:SetAngles(v.ang)
		a:SetCPNum(i)
		a:SetTall(v.tall)
		a:SetRing(v.ring or false)
		a:Spawn()
	end

	LoadCheckpoints()

	if entities then
		for _, v in ipairs(entities) do
			-- Old courses have their checkpoints here too, without a number
			if v.ent == "tt_cp" or v.ent == "br_spawn" then continue end

			local a = ents.Create(v.ent)
			if not IsValid(a) then continue end

			local dontsetpos = nil

			if entreadfunc[v.ent] then
				dontsetpos = entreadfunc[v.ent](a, v)
			end

			if not dontsetpos then
				a:SetPos(v.pos)
				a:SetAngles(v.ang)
			end

			a:Spawn()
		end
	end

	for _, v in ipairs(spawnables) do
		SpawnSpawnable(v.id, v.pos, v.ang, v.weapon, v.noai)
	end

	if pos ~= vector_origin then
		local a = ents.Create("br_spawn")
		a:SetPos(pos)
		a:SetAngles(Angle(0, ang, 0))
		a:Spawn()
	end

	Course_StartPos:Set(pos)

	Course_StartAng = ang
	Course_Name = name
	Course_ID = id
	Course_Speed = speed
	Course_AuthorTime = course.authortime or 0
	Course_Rules = course.rules

	Beatrun_ApplyRules()

	loadedcourse = {
		id = id,
		inner = raw.inner,
		speed = speed,
		authortime = course.authortime,
		addons = course.addons,
		mapchanged = course.map == game.GetMap() and course.mapversion ~= nil and course.mapversion ~= game.GetMapVersion()
	}

	Course_Sync()

	MarkCourseClean()

	for _, v in pairs(player.GetAll()) do
		v.BuildModeUndo = nil
		v.BuildModeRedo = nil

		Beatrun_StopPractice(v)

		v:SetNW2Float("PBTime", 0)
		v:SetNW2Int("CPNum", 1)
		v:SetMoveType(MOVETYPE_WALK)
		v:Spawn()
	end

	return true
end

net.Receive("BuildMode_ReadCourse", Beatrun_ReadCourseNet)

function CourseData(name, speed)
	UpdateSpawn()

	local save = {
		props = {},
		cps = {},
		pos = Course_StartPos,
		ang = Course_StartAng,
		name = name or os.date("%H:%M:%S - %Y/%m/%d", os.time()),
		entities = {},
		speed = speed or 0,
		spawnables = {},
		rules = next(Course_Rules) and Course_Rules or nil
	}

	for _, v in ipairs(ents.GetAll()) do
		-- Entities of the map itself come back with CleanUpMap, saving them would make copies
		if not v:GetNW2Bool("BRProtected") and not v:CreatedByMap() then
			local class = v:GetClass()
			local spawnable = BuildModeEntitySpawnable(v)

			if spawnable then
				table.insert(save.spawnables, {
					id = spawnable,
					pos = v:GetNW2Vector("BRSpawnPos", v:GetPos()),
					ang = v:GetNW2Angle("BRSpawnAng", v:GetAngles()),
					weapon = v:IsNPC() and v:GetNW2String("BRWeapon") or nil,
					noai = v:IsNPC() and v:GetNW2Bool("BRNoAI") or nil
				})
			elseif class == "prop_physics" then
				local hr = false

				if v:GetMaterial() == "medge/redplainplastervertex" then hr = true end

				table.insert(save.props, {
					model = v:GetModel():lower(),
					pos = v:GetPos(),
					ang = v:GetAngles(),
					hr = hr
				})
			elseif buildmode_ents[class] and class ~= "tt_cp" and class ~= "br_spawn" then
				local index = table.insert(save.entities, {
					ent = class,
					pos = v:GetPos(),
					ang = v:GetAngles()
				})

				if entsavefunc[class] then
					entsavefunc[class](v, save.entities[index])
				end
			end
		end
	end

	for _, snap in ipairs(killed) do
		table.insert(save.spawnables, { id = snap.spawnable, pos = snap.pos, ang = snap.ang, weapon = snap.weapon, noai = snap.noai })
	end

	-- Numbers can have gaps after deleting a checkpoint
	local cps = ents.FindByClass("tt_cp")
	table.sort(cps, function(a, b) return a:GetCPNum() < b:GetCPNum() end)

	for _, v in ipairs(cps) do
		if v:GetCPNum() <= 0 then continue end

		local ring, tilted = v:GetRing(), v:IsTilted()
		local tall = v:GetTall() and not ring

		if tall and not tilted then
			table.insert(save.cps, v:GetPos())
		else
			table.insert(save.cps, { pos = v:GetPos(), ang = tilted and v:GetAngles() or nil, tall = tall or nil, ring = ring or nil })
		end
	end

	return save
end

local function CourseWarnings(save, ply)
	local warnings = {}

	local function Warn(key, value) table.insert(warnings, { key, value }) end

	local course, err = Beatrun_ValidateCourse(save)

	if course then
		local lost = course.dropped + #ents.FindByClass("tt_cp") - #save.cps
		if lost > 0 then Warn("lost", lost) end
	else
		Warn("invalid", err)
	end

	if not BuildModeHasSpawn() then
		Warn("nospawn")
	else
		-- Raised, so slopes and steps under the spawn don't count
		local start = Course_StartPos + Vector(0, 0, 18)
		local mins, maxs = ply:GetHull()
		maxs.z = maxs.z - 18

		local tr = util.TraceHull({
			start = start,
			endpos = start - Vector(0, 0, 200),
			mins = mins,
			maxs = maxs,
			mask = MASK_PLAYERSOLID,
			filter = player.GetAll()
		})

		if tr.StartSolid then
			Warn("spawnstuck")
		elseif not tr.Hit or tr.HitSky then
			Warn("spawnair")
		end
	end

	local cps = course and course.cps or {}

	for i, cp in ipairs(cps) do
		for j = i + 1, #cps do
			if cp.pos:DistToSqr(cps[j].pos) < 256 then Warn("samecheckpoint", i .. ", " .. j) end
		end

		if #warnings > 5 then break end
	end

	return warnings
end

-- The client asks with the version it has and gets an answer only if something changed
net.Receive("BuildMode_ObjectList", function(len, ply)
	if not ply.BuildMode then return end

	local version = editseq .. " " .. Course_ID
	if net.ReadString() == version then return end

	local objects = {}

	for _, ent in ipairs(PlacedEntities()) do
		local class = ent:GetClass()

		table.insert(objects, {
			index = ent:EntIndex(),
			id = BuildModeEntitySpawnable(ent) or class == "prop_physics" and string.lower(ent:GetModel()) or class,
			pos = ent:GetPos(),
			cpnum = class == "tt_cp" and ent:GetCPNum() or nil
		})
	end

	Beatrun_SendCourseChunks("BuildMode_ObjectList", util.Compress(util.TableToJSON({ version = version, objects = objects })), ply)
end)

net.Receive("BuildMode_SaveCourse", function(len, ply)
	if not CanBuild(ply) then
		BeatrunNotify(ply, "#beatrun.coursesmenu.notification.save.notallowed", NOTIFY_ERROR, 5)

		return
	end

	local save = CourseData(net.ReadString(), net.ReadUInt(11))

	net.Start("BuildMode_CourseWarnings")
		net.WriteTable(CourseWarnings(save, ply), true)
		net.WriteUInt(editseq, 32)
	net.Send(ply)

	Beatrun_SendCourseChunks("BuildMode_SaveCourse", util.Compress(EncodeSave(save)), ply)
end)

net.Receive("BuildMode_Drag", function(len, ply)
	if not ply.BuildMode then return end

	local selected = net.ReadTable()
	local moved = {}

	for k, v in pairs(selected) do
		if CanEdit(ply, k) then
			local pose = EntityPose(k)
			local pos = v.pos or pose.pos

			table.insert(moved, pose)

			SetEntityPose(k, pos, v.ang or pose.ang, pose.endpos and pose.endpos + pos - pose.pos)
		end
	end

	if #moved > 0 then PushUndo(ply, { kind = "move", items = moved }) end
end)

local function ReadFloatVector()
	return Vector(net.ReadFloat(), net.ReadFloat(), net.ReadFloat())
end

-- The client sends the change and not new positions: they are less precise there
net.Receive("BuildMode_Transform", function(len, ply)
	if not ply.BuildMode then return end

	local pivot, axis, delta = ReadFloatVector(), ReadFloatVector(), ReadFloatVector()
	local deg = net.ReadFloat()
	-- 1 and 2 move only the start or the end of a zipline or a rope
	local part = net.ReadUInt(2)
	local copy = net.ReadBool()
	local sum = pivot:LengthSqr() + axis:LengthSqr() + delta:LengthSqr() + deg

	-- NaN and infinity
	if sum ~= sum or math.abs(sum) == inf then return end

	local list, moved = {}, {}

	for _ = 1, net.ReadUInt(16) do table.insert(list, net.ReadEntity()) end

	local function NewPose(pose)
		local pos, ang = BuildModeTransform(pose.pos, pose.ang, pivot, axis, deg, delta)
		local endpos = pose.endpos and BuildModeTransform(pose.endpos, pose.ang, pivot, axis, deg, delta)

		if endpos and part == 1 then endpos = pose.endpos end
		if endpos and part == 2 then pos = pose.pos end

		return pos, ang, endpos
	end

	-- All or nothing, so the selection keeps its shape
	for _, ent in ipairs(list) do
		if IsBuildEntity(ent) then
			local pos, _, endpos = NewPose(EntityPose(ent))

			if IsPosOutsideMap(pos) or endpos and IsPosOutsideMap(endpos) then return NotifyOutsideMap(ply) end
		end
	end

	if copy then list = CopyEntities(list) end

	for _, ent in ipairs(list) do
		if CanEdit(ply, ent) then
			local pose = EntityPose(ent)
			local pos, ang, endpos = NewPose(pose)

			table.insert(moved, pose)

			SetEntityPose(ent, pos, ang, endpos)
		end
	end

	if copy then return SendCopies(ply, list) end
	if #moved > 0 then PushUndo(ply, { kind = "move", items = moved }) end
end)

local POSE_PROPERTIES = {
	x = { "pos", 1 },
	y = { "pos", 2 },
	z = { "pos", 3 },
	endx = { "endpos", 1 },
	endy = { "endpos", 2 },
	endz = { "endpos", 3 },
	pitch = { "ang", 1 },
	yaw = { "ang", 2 },
	roll = { "ang", 3 }
}

net.Receive("BuildMode_Property", function(len, ply)
	if not ply.BuildMode then return end

	local list = {}

	for _ = 1, net.ReadUInt(16) do
		local ent = net.ReadEntity()
		if CanEdit(ply, ent) then table.insert(list, ent) end
	end

	local name = net.ReadString()
	local value = net.ReadFloat()

	if #list == 0 or value ~= value then return end

	value = math.Clamp(value, -32768, 32768)

	local part = POSE_PROPERTIES[name]

	if part and part[1] ~= "ang" and IsOutsideMap(value, part[2]) then return NotifyOutsideMap(ply) end

	if part then
		local old, poses = {}, {}

		for _, ent in ipairs(list) do
			local pose = EntityPose(ent)

			if pose[part[1]] then
				table.insert(old, EntityPose(ent))
				table.insert(poses, pose)
			end
		end

		if #old == 0 then return end

		PushUndo(ply, { kind = "move", items = old })

		for _, pose in ipairs(poses) do
			pose[part[1]][part[2]] = value

			SetEntityPose(pose.ent, pose.pos, pose.ang, pose.endpos)
		end

		return
	end

	-- The rest is edited only one entity at a time
	local ent = list[1]
	local property = PROPERTIES[name]
	local old = property and property.get(ent)
	if not old then return end

	PushUndo(ply, { kind = "property", ent = ent, name = name, value = old })

	property.set(ent, value)

	if name == "cpnum" then LoadCheckpoints() end
end)
