BuildModeTool = "move"
BuildModeLocalAxes = false

local axiscolors = { Color(230, 60, 60), Color(80, 200, 80), Color(70, 120, 255) }
local planecolors = { ColorAlpha(axiscolors[1], 90), ColorAlpha(axiscolors[2], 90), ColorAlpha(axiscolors[3], 90) }
local color_hovered = Color(255, 220, 60)
local color_center = Color(230, 230, 230)

local worldaxes = { Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1) }
local RING_SEGMENTS = 48

-- Which part of a zipline or a rope moves, 0 is the whole selection
local PART_ALL, PART_START, PART_END = 0, 1, 2

local hovered, active = nil, nil

local function EntityCenter(ent)
	-- A checkpoint is 10000 units tall
	if ent:GetClass() == "tt_cp" or ent:IsNPC() or ent == playerstart then return ent:GetPos() end

	return ent:LocalToWorld(ent:OBBCenter())
end

local function SelectionPivot()
	local pivot, count, first = Vector(), 0, nil

	for ent, _ in pairs(buildmode_selected) do
		if IsValid(ent) then
			pivot:Add(EntityCenter(ent))
			count = count + 1
			first = first or ent
		end
	end

	if count > 0 then return pivot / count, first end
end

local function GizmoPlaces()
	local pivot, first = SelectionPivot()
	if not pivot then return {} end

	local places = { { part = PART_ALL, pivot = pivot } }

	if BuildModeTool == "move" and first.GetEndPos and table.Count(buildmode_selected) == 1 then
		table.insert(places, { part = PART_START, pivot = first:GetPos() })
		table.insert(places, { part = PART_END, pivot = first:GetEndPos() })
	end

	return places, first
end

local function GizmoAxes(ent)
	if not BuildModeLocalAxes then return worldaxes end

	local ang = ent:GetAngles()

	return { ang:Forward(), -ang:Right(), ang:Up() }
end

local function GizmoSize(pivot)
	local campos = BuildModeGetCamera()

	return pivot:Distance(campos) * 0.13 * math.tan(math.rad(GetConVar("Beatrun_FOV"):GetInt() * 0.5))
end

-- How far along the axis the closest point to the cursor ray is, and how far the ray misses it
local function AxisUnderCursor(pivot, axis)
	local campos, dir = BuildModeGetCamera()
	local w = pivot - campos
	local b = axis:Dot(dir)
	local denom = 1 - b * b
	if denom < 0.001 then return end

	local along = (b * dir:Dot(w) - axis:Dot(w)) / denom
	local ray = dir:Dot(w) + along * b
	if ray < 0 then return end

	return along, (w + axis * along - dir * ray):Length()
end

local function PlaneUnderCursor(pivot, normal)
	local campos, dir = BuildModeGetCamera()

	return util.IntersectRayWithPlane(campos, dir, pivot, normal)
end

local function OtherAxes(i)
	return i % 3 + 1, (i + 1) % 3 + 1
end

local function FindHandle(pivot, axes, size)
	local best, bestmiss = nil, math.huge

	if BuildModeTool == "rotate" then
		for i = 1, 3 do
			local hit = PlaneUnderCursor(pivot, axes[i])
			local miss = hit and math.abs(hit:Distance(pivot) - size)

			if miss and miss < size * 0.08 and miss < bestmiss then
				best, bestmiss = { kind = "ring", axis = i }, miss
			end
		end

		return best
	end

	local campos, dir = BuildModeGetCamera()
	if util.DistanceToLine(campos, campos + dir * 100000, pivot) < size * 0.1 then return { kind = "center" } end

	for i = 1, 3 do
		local along, miss = AxisUnderCursor(pivot, axes[i])

		if along and along > 0 and along < size * 1.15 and miss < size * 0.07 and miss < bestmiss then
			best, bestmiss = { kind = "axis", axis = i }, miss
		end
	end

	if best then return best end

	for i = 1, 3 do
		local hit = PlaneUnderCursor(pivot, axes[i])

		if hit then
			local j, k = OtherAxes(i)
			local u, v = (hit - pivot):Dot(axes[j]), (hit - pivot):Dot(axes[k])

			if u > size * 0.3 and u < size * 0.55 and v > size * 0.3 and v < size * 0.55 then return { kind = "plane", axis = i } end
		end
	end
end

local function HandleValue(gizmo)
	if gizmo.kind == "axis" then return (AxisUnderCursor(gizmo.pivot, gizmo.axes[gizmo.axis])) end
	if gizmo.kind == "center" then return PlaneUnderCursor(gizmo.pivot, gizmo.normal) end

	return PlaneUnderCursor(gizmo.pivot, gizmo.axes[gizmo.axis])
end

local function ClearPreview(ent)
	if not IsValid(ent) then return end

	ent:SetRenderOrigin(nil)
	ent:SetRenderAngles(nil)
end

-- Without the delay entities jump back until the server moves them
function BuildModeClearPreview(list)
	timer.Simple(0.2 + LocalPlayer():Ping() / 1000, function()
		for ent, _ in pairs(list) do ClearPreview(ent) end
	end)
end

function BuildModeGizmoActive()
	return active ~= nil
end

function BuildModeGizmoCancel()
	if not active then return end

	for ent, _ in pairs(active.ents) do ClearPreview(ent) end

	active = nil
end

-- Returns true if the click was on the gizmo
function BuildModeGizmoPress()
	if not hovered then return false end

	local _, first = SelectionPivot()
	if not first then return false end

	local _, _, camang = BuildModeGetCamera()

	active = {
		kind = hovered.kind,
		axis = hovered.axis,
		part = hovered.part,
		axes = GizmoAxes(first),
		normal = camang:Forward(),
		pivot = hovered.pivot,
		delta = Vector(),
		deg = 0,
		ents = {}
	}

	active.start = HandleValue(active)

	if not active.start then
		active = nil

		return false
	end

	for ent, _ in pairs(buildmode_selected) do
		if IsValid(ent) then active.ents[ent] = { pos = ent:GetPos(), ang = ent:GetAngles() } end
	end

	if active.part == PART_ALL then active.mins, active.maxs = BuildModePropsBox(active.ents) end

	return true
end

-- Faces of the props nearby are more important than the grid
local function SnappedDelta(axes, values)
	local raw, delta = Vector(), Vector()

	for n, axis in ipairs(axes) do raw:Add(axis * values[n]) end

	-- A click without moving the mouse shouldn't move anything
	local moved = active.mins and raw:LengthSqr() > 1
	local shifts = moved and BuildModeFaceShifts(active.mins + raw, active.maxs + raw, axes, active.ents) or {}

	for n, axis in ipairs(axes) do
		delta:Add(axis * (shifts[n] and values[n] + shifts[n] or BuildModeSnapToGrid(values[n])))
	end

	return delta
end

local function UpdateDrag()
	local value = HandleValue(active)
	if not value then return end

	local axes, i = active.axes, active.axis

	if active.kind == "axis" then
		active.delta = SnappedDelta({ axes[i] }, { value - active.start })
	elseif active.kind == "ring" then
		local u = (active.start - active.pivot):GetNormalized()
		local v = axes[i]:Cross(u)
		local offset = value - active.pivot

		active.deg = BuildModeSnapAngle(math.deg(math.atan2(offset:Dot(v), offset:Dot(u))))
	else
		local diff = value - active.start
		local free, values = {}, {}

		for j = 1, 3 do
			if j ~= i then
				local axis = i and axes[j] or worldaxes[j]

				table.insert(free, axis)
				table.insert(values, diff:Dot(axis))
			end
		end

		active.delta = SnappedDelta(free, values)
	end
end

local function RotationAxis()
	return active.kind == "ring" and active.axes[active.axis] or worldaxes[3]
end

local function FinishDrag()
	local ents = active.ents

	if active.deg == 0 and active.delta:IsZero() then
		BuildModeGizmoCancel()

		return
	end

	surface.PlaySound("buttonclick.ogg")

	-- The spawn isn't an entity on the server
	local spawn = ents[playerstart]

	if spawn then
		local pos, ang = BuildModeTransform(spawn.pos, spawn.ang, active.pivot, RotationAxis(), active.deg, active.delta)

		BuildModeSetSpawn(pos, ang.y)
		ClearPreview(playerstart)

		ents[playerstart] = nil
	end

	if table.IsEmpty(ents) then
		active = nil

		return
	end

	net.Start("BuildMode_Transform")
		for _, vec in ipairs({ active.pivot, RotationAxis(), active.delta }) do
			net.WriteFloat(vec.x)
			net.WriteFloat(vec.y)
			net.WriteFloat(vec.z)
		end

		net.WriteFloat(active.deg)
		net.WriteUInt(active.part, 2)
		net.WriteUInt(table.Count(ents), 16)

		for ent, _ in pairs(ents) do net.WriteEntity(ent) end
	net.SendToServer()

	active = nil

	BuildModeClearPreview(ents)
end

local function DrawAxis(pivot, axis, size, color)
	local tip = size * 0.05
	local tipsize = Vector(tip, tip, tip)

	render.DrawBeam(pivot + axis * size * 0.12, pivot + axis * size, size * 0.03, 0, 1, color)
	render.DrawBox(pivot + axis * size, axis:Angle(), -tipsize, tipsize, color)
end

local function DrawPlane(pivot, a, b, size, color)
	local from, to = size * 0.3, size * 0.55
	local p1, p2 = pivot + a * from + b * from, pivot + a * to + b * from
	local p3, p4 = pivot + a * to + b * to, pivot + a * from + b * to

	render.DrawQuad(p1, p2, p3, p4, color)
	render.DrawQuad(p4, p3, p2, p1, color)
end

local function DrawRing(pivot, a, b, size, color)
	local last = pivot + a * size

	for i = 1, RING_SEGMENTS do
		local rad = i / RING_SEGMENTS * math.pi * 2
		local point = pivot + a * math.cos(rad) * size + b * math.sin(rad) * size

		render.DrawBeam(last, point, size * 0.03, 0, 1, color)

		last = point
	end
end

local function DrawGizmo(pivot, axes, size, handle)
	local function HandleColor(kind, i, color)
		return handle and handle.kind == kind and handle.axis == i and color_hovered or color
	end

	for i = 1, 3 do
		local j, k = OtherAxes(i)

		if BuildModeTool == "rotate" then
			DrawRing(pivot, axes[j], axes[k], size, HandleColor("ring", i, axiscolors[i]))
		else
			DrawPlane(pivot, axes[j], axes[k], size, HandleColor("plane", i, planecolors[i]))
			DrawAxis(pivot, axes[i], size, HandleColor("axis", i, axiscolors[i]))
		end
	end

	if BuildModeTool == "move" then
		local half = size * 0.06
		local halfsize = Vector(half, half, half)

		render.DrawBox(pivot, angle_zero, -halfsize, halfsize, HandleColor("center", nil, color_center))
	end
end

-- Only one end moves, so there is no box to move with it
local function DrawPartPreview(ent)
	local from, to = ent:GetPos(), ent:GetEndPos()

	if active.part == PART_START then from = from + active.delta else to = to + active.delta end

	render.SetColorMaterialIgnoreZ()
	render.DrawBeam(from, to, 5, 0, 1, color_hovered)
end

function BuildModeGizmo(depth, skybox, skybox3d)
	if depth or skybox or skybox3d then return end

	if active then
		if input.IsMouseDown(MOUSE_LEFT) then UpdateDrag() end

		for ent, pose in pairs(active.ents) do
			if not IsValid(ent) then
				active.ents[ent] = nil
			elseif active.part ~= PART_ALL then
				DrawPartPreview(ent)
			else
				local pos, ang = BuildModeTransform(pose.pos, pose.ang, active.pivot, RotationAxis(), active.deg, active.delta)

				ent:SetRenderOrigin(pos)
				ent:SetRenderAngles(ang)
			end
		end

		if not input.IsMouseDown(MOUSE_LEFT) then FinishDrag() end
	end

	render.SetColorMaterialIgnoreZ()

	if active then
		local pivot = active.pivot + active.delta

		DrawGizmo(pivot, active.axes, GizmoSize(pivot), active)

		return
	end

	hovered = nil

	local state = BuildModeGetState()
	if BuildModeIndex ~= 0 or state.dragging then return end

	local places, first = GizmoPlaces()
	if #places == 0 then return end

	local axes = GizmoAxes(first)

	if not state.camera and not BeatrunUI.IsCursorOverUI() then
		for _, place in ipairs(places) do
			local handle = FindHandle(place.pivot, axes, GizmoSize(place.pivot))

			if handle then
				hovered = handle
				hovered.part = place.part
				hovered.pivot = place.pivot

				break
			end
		end
	end

	for _, place in ipairs(places) do
		DrawGizmo(place.pivot, axes, GizmoSize(place.pivot), hovered and hovered.part == place.part and hovered)
	end
end

function BuildModeFocus()
	local pivot = SelectionPivot()
	if not pivot then return end

	local radius = 60

	for ent, _ in pairs(buildmode_selected) do
		if IsValid(ent) then
			local entradius = ent:GetClass() == "tt_cp" and 100 or ent:BoundingRadius()
			radius = math.max(radius, pivot:Distance(EntityCenter(ent)) + entradius)
		end
	end

	local campos, _, camang = BuildModeGetCamera()
	campos:Set(pivot - camang:Forward() * radius * 2.5)
end
