BuildModeFaceSnap = true

-- Model bounds are this much bigger than the model itself on every side
local BOUNDS_PADDING = Vector(0.25, 0.25, 0.25)

function BuildModeFaceSnapOn()
	return BuildModeFaceSnap and not input.IsKeyDown(KEY_LALT)
end

function BuildModeWorldBox(pos, ang, mins, maxs)
	local center = pos + BuildModeRotatedCenter(mins, maxs, ang)
	local half = (maxs - mins) * 0.5 - BOUNDS_PADDING
	local forward, right, up = ang:Forward(), ang:Right(), ang:Up()
	local extent = Vector()

	for i = 1, 3 do
		extent[i] = math.abs(forward[i]) * half.x + math.abs(right[i]) * half.y + math.abs(up[i]) * half.z
	end

	return center - extent, center + extent
end

-- Returns nothing if there are no props in the list
function BuildModePropsBox(list)
	local mins, maxs

	for ent, _ in pairs(list) do
		if IsValid(ent) and ent:GetClass() == "prop_physics" then
			local entmins, entmaxs = BuildModeWorldBox(ent:GetPos(), ent:GetAngles(), ent:GetRenderBounds())

			mins, maxs = mins or entmins, maxs or entmaxs

			for i = 1, 3 do
				mins[i] = math.min(mins[i], entmins[i])
				maxs[i] = math.max(maxs[i], entmaxs[i])
			end
		end
	end

	return mins, maxs
end

local function IsNear(mins, maxs, box, i, distance)
	return mins[i] - distance < box.maxs[i] and maxs[i] + distance > box.mins[i]
end

local function FindShift(mins, maxs, boxes, axis, distance)
	local best, bestdistance = nil, distance

	for _, box in ipairs(boxes) do
		for i = 1, 3 do
			if math.abs(axis[i]) > 0.3 and IsNear(mins, maxs, box, i % 3 + 1, distance) and IsNear(mins, maxs, box, (i + 1) % 3 + 1, distance) then
				for _, gap in ipairs({ box.mins[i] - maxs[i], box.maxs[i] - mins[i], box.mins[i] - mins[i], box.maxs[i] - maxs[i] }) do
					local shift = gap / axis[i]

					if math.abs(shift) < bestdistance then best, bestdistance = shift, math.abs(shift) end
				end
			end
		end
	end

	return best
end

-- For every axis returns how far to move the box along it to line up with a prop nearby, or nil
function BuildModeFaceShifts(mins, maxs, axes, ignore)
	local shifts = {}
	if not mins or not BuildModeFaceSnapOn() then return shifts end

	local campos = BuildModeGetCamera()
	local distance = math.Clamp(campos:Distance((mins + maxs) * 0.5) * 0.01, 4, 16)
	local margin = Vector(distance, distance, distance)
	local boxes = {}

	for _, ent in ipairs(ents.FindInBox(mins - margin, maxs + margin)) do
		if ent:GetClass() == "prop_physics" and not ignore[ent] and not BuildModeHidden[ent] then
			local entmins, entmaxs = BuildModeWorldBox(ent:GetPos(), ent:GetAngles(), ent:GetRenderBounds())

			table.insert(boxes, { mins = entmins, maxs = entmaxs })
		end
	end

	for n, axis in ipairs(axes) do shifts[n] = FindShift(mins, maxs, boxes, axis, distance) end

	return shifts
end
