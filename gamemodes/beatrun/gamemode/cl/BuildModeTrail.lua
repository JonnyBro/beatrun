local MAX_POINTS = 3000
local MIN_JUMP = 48

local color_ground = Color(230, 230, 230)

local trail = {}
local takeoff = nil
local nextpoint = 0
local splits = {}
local runstart = nil

local function LengthText(length, height)
	return language.GetPhrase("beatrun.buildmode.length"):format(math.Round(length), string.format("%.1f", length / 52.49)) .. " | " .. language.GetPhrase("beatrun.buildmode.height"):format(height)
end

local function IsFlying(ply)
	if ply:OnGround() or ply:InVehicle() or ply:GetMoveType() == MOVETYPE_NOCLIP then return false end
	if ply:GetWallrun() ~= 0 or ply:GetClimbing() ~= 0 or ply:GetMantle() ~= 0 or ply:GetGrappling() then return false end

	for _, ent in ipairs({ ply:GetSwingbar(), ply:GetSwingpipe(), ply:GetNW2Entity("Swingrope"), ply:GetLadder(), ply:GetZipline() }) do
		if IsValid(ent) then return false end
	end

	return true
end

local function RecordTrail()
	-- The last try stays until the next one really starts
	if CurTime() < Course_StartTime then return end

	if runstart ~= Course_StartTime then
		runstart = Course_StartTime
		trail, splits = {}, {}
		takeoff = nil
	end

	local ply = LocalPlayer()
	local pos = ply:GetPos()
	local flying = IsFlying(ply)
	local last = trail[#trail]

	-- Respawned at a checkpoint
	local jumped = last and last.pos:Distance(pos) > 300
	if jumped then last, takeoff = nil, nil end

	local changed = not last or last.flying ~= flying
	if not changed and (CurTime() < nextpoint or last.pos:DistToSqr(pos) < 256) then return end

	nextpoint = CurTime() + 0.05

	local point = { pos = pos, flying = flying, jumped = jumped }

	if flying then
		takeoff = takeoff or last and last.pos or pos
	elseif takeoff then
		if takeoff:Distance(pos) > MIN_JUMP then point.takeoff = takeoff end

		takeoff = nil
	end

	table.insert(trail, point)

	if #trail > MAX_POINTS then table.remove(trail, 1) end
end

hook.Add("BuildModeState", "BuildModeTrail", function(state, play)
	if not state and play then
		runstart = nil

		hook.Add("Think", "BuildModeTrail", RecordTrail)

		return
	end

	hook.Remove("Think", "BuildModeTrail")

	if not play then trail, splits = {}, {} end
end)

hook.Add("BeatrunCheckpoint", "BuildModeTrail", function(num, split, total)
	if not LocalPlayer().BuildModePlaying then return end

	for _, cp in ipairs(ents.FindByClass("tt_cp")) do
		if cp:GetCPNum() == num then splits[cp] = { split = split, total = total } end
	end
end)

-- The time since the start and since the previous checkpoint
function BuildModeSplitText(cp)
	local time = splits[cp]
	if not time then return "" end

	return string.format(" | %s (+%s)", string.FormattedTime(time.total, "%02i:%02i:%03i"), string.FormattedTime(time.split, "%02i:%02i:%03i"))
end

hook.Add("PostDrawTranslucentRenderables", "BuildModeTrail", function(depth, skybox, skybox3d)
	if not BuildMode or depth or skybox or skybox3d then return end

	for i = 2, #trail do
		local from, to = trail[i - 1], trail[i]

		if not to.jumped then render.DrawLine(from.pos, to.pos, from.flying and BEATRUN_ACCENT or color_ground, true) end
	end
end)

local MAX_PADS = 8
local PAD_STEP = 0.05
local PAD_STEPS = 240

local padpaths = {}
-- A bit lower than the player, or next to an upright pad on the floor it would start inside of the floor
local PAD_HULL = Vector(16, 16, 34)

-- The flight of a player who steps on the pad without any speed, from the middle of the pad. Positions are at the feet
local function AddPadPath(pos, ang, power)
	local up = ang:Up()
	local tr = { mins = -PAD_HULL, maxs = PAD_HULL, mask = MASK_PLAYERSOLID, filter = player.GetAll() }
	local start = pos + up * (8 + math.abs(up.x) * PAD_HULL.x + math.abs(up.y) * PAD_HULL.y + math.abs(up.z) * PAD_HULL.z)
	local vel, gravity = up * power, GetConVar("sv_gravity"):GetFloat()
	local feet = Vector(0, 0, PAD_HULL.z)
	local path = { start - feet, apex = start - feet, base = pos }
	local last = start

	for i = 1, PAD_STEPS do
		local t = i * PAD_STEP

		tr.start = last
		tr.endpos = start + vel * t - Vector(0, 0, gravity * t * t * 0.5)

		local out = util.TraceHull(tr)
		last = out.HitPos

		local point = last - feet
		table.insert(path, point)

		if point.z > path.apex.z then path.apex = point end
		if out.Hit then break end
	end

	table.insert(padpaths, path)
end

local function UpdatePadPaths()
	padpaths = {}

	if BuildModeIndex == "br_jumppad" then
		AddPadPath(BuildModePos, BuildModeAngle, scripted_ents.GetStored("br_jumppad").t.DefaultPower)
	end

	for ent, _ in pairs(buildmode_selected) do
		if #padpaths >= MAX_PADS then break end

		if IsValid(ent) and ent:GetClass() == "br_jumppad" then
			AddPadPath(ent:GetRenderOrigin() or ent:GetPos(), ent:GetRenderAngles() or ent:GetAngles(), ent:GetPower())
		end
	end
end

hook.Add("PostDrawTranslucentRenderables", "BuildModePadPath", function(depth, skybox, skybox3d)
	if not BuildMode or depth or skybox or skybox3d then return end

	UpdatePadPaths()

	for _, path in ipairs(padpaths) do
		for i = 2, #path do render.DrawLine(path[i - 1], path[i], BEATRUN_ACCENT, true) end
	end
end)

local function DrawPadTags()
	for _, path in ipairs(padpaths) do
		local jump = path[#path] - path.base

		if path.apex.z > path[1].z then BuildModeDrawWorldTag(path.apex, language.GetPhrase("beatrun.buildmode.height"):format(string.format("%+d", math.Round(path.apex.z - path.base.z))), BEATRUN_ACCENT) end

		if jump:Length2D() > MIN_JUMP then BuildModeDrawWorldTag(path[#path], LengthText(jump:Length2D(), string.format("%+d", math.Round(jump.z))), BEATRUN_ACCENT) end
	end
end

local function DrawSelectedDistance()
	if table.Count(buildmode_selected) ~= 2 then return end

	local boxes = {}

	for ent, _ in pairs(buildmode_selected) do
		if not IsValid(ent) then return end

		local pos = ent:GetRenderOrigin() or ent:GetPos()
		local mins, maxs = pos, pos

		if ent:GetClass() == "prop_physics" then
			mins, maxs = BuildModeWorldBox(pos, ent:GetRenderAngles() or ent:GetAngles(), ent:GetRenderBounds())
		end

		table.insert(boxes, { mins = mins, maxs = maxs, center = (mins + maxs) * 0.5 })
	end

	local a, b = boxes[1], boxes[2]
	local x = math.max(a.mins.x - b.maxs.x, b.mins.x - a.maxs.x, 0)
	local y = math.max(a.mins.y - b.maxs.y, b.mins.y - a.maxs.y, 0)

	-- Between the tops, that's where the player runs
	BuildModeDrawWorldTag((a.center + b.center) * 0.5, LengthText(math.sqrt(x * x + y * y), math.Round(math.abs(a.maxs.z - b.maxs.z))), color_white)
end

hook.Add("HUDPaint", "BuildModeTrail", function()
	if not BuildMode then return end

	for _, point in ipairs(trail) do
		if point.takeoff then
			local jump = point.pos - point.takeoff

			BuildModeDrawWorldTag((point.pos + point.takeoff) * 0.5, LengthText(jump:Length2D(), string.format("%+d", math.Round(jump.z))), BEATRUN_ACCENT)
		end
	end

	DrawPadTags()
	DrawSelectedDistance()
end)
