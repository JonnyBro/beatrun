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

	return string.format(" | %s (+%s)", string.FormattedTime(time.total, "%02i:%02i:%02i"), string.FormattedTime(time.split, "%02i:%02i:%02i"))
end

hook.Add("PostDrawTranslucentRenderables", "BuildModeTrail", function(depth, skybox, skybox3d)
	if not BuildMode or depth or skybox or skybox3d then return end

	for i = 2, #trail do
		local from, to = trail[i - 1], trail[i]

		if not to.jumped then render.DrawLine(from.pos, to.pos, from.flying and BEATRUN_ACCENT or color_ground, true) end
	end
end)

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

	DrawSelectedDistance()
end)
