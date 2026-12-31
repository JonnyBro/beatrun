Checkpoints = Checkpoints or {}

CheckpointNumber = CheckpointNumber or 1

local Checkpoints = Checkpoints

Course_StartTime = 0
Course_GoTime = 0
Course_EndTime = 0
Course_ID = Course_ID or ""
Course_Name = Course_Name or ""
Course_Speed = Course_Speed or 0

local cptimes = {}
local lastcptime = 0
local pbtimes = nil
local pbtotal = 0
local color_positive = Color(0, 255, 0, 255)
local color_negative = Color(255, 0, 0, 255)
local color_neutral = Color(200, 200, 200, 255)
local timetext = ""
local timealpha = 1000
local timecolor = color_neutral

local showspeedometer, hudstats, speedometermode
-- Created in cl/HUD.lua, which loads after this file
local hudhidden, hudtextcolor
local textcolorstring, textcolor

if CLIENT then
	showspeedometer = CreateClientConVar("Beatrun_ShowSpeedometer", 1, true, true, language.GetPhrase("beatrun.convars.showspeedometer"), 0, 1)
	hudstats = CreateClientConVar("Beatrun_HUDStats", "0", true, false, "", 0, 1)
	speedometermode = CreateClientConVar("Beatrun_SpeedometerMode", 1, true, true, language.GetPhrase("beatrun.convars.speedometermode"), 1, 3)
end

if SERVER then
	util.AddNetworkString("Checkpoint_Hit")
	util.AddNetworkString("Checkpoint_Finish")
	util.AddNetworkString("Course_Practice")
end

function LoadCheckpoints()
	table.Empty(Checkpoints)

	if CLIENT then
		timer.Simple(1, function()
			for _, v in pairs(ents.FindByClass("tt_cp")) do
				if IsValid(v) and v.GetCPNum then
					Checkpoints[v:GetCPNum()] = v
				end
			end
		end)
	else
		for _, v in pairs(ents.FindByClass("tt_cp")) do
			Checkpoints[v:GetCPNum()] = v
		end
	end
end

function Beatrun_GetPractice(ply)
	return ply:GetNW2Int("PracticeCP", 0)
end

if SERVER then
	local function CanPractice(num)
		return IsValid(Checkpoints[num]) and IsValid(Checkpoints[num + 1])
	end

	function Beatrun_StopPractice(ply)
		ply:SetNW2Int("PracticeCP", 0)
		ply.CPHistory = nil
	end

	function Beatrun_LoadPractice(ply)
		local num = Beatrun_GetPractice(ply)
		if num == 0 then return false end

		if not CanPractice(num) then
			Beatrun_StopPractice(ply)

			return false
		end

		local save = ply.CPHistory and ply.CPHistory[num]

		if not save then
			local pos = Checkpoints[num]:GetStandPos()

			save = {
				pos = pos,
				ang = Angle(0, (Checkpoints[num + 1]:GetPos() - pos):Angle().y, 0),
				vel = vector_origin
			}
		end

		ply.CPSavePos = save.pos
		ply.CPSaveAng = save.ang
		ply.CPSaveVel = save.vel
		ply.CPSaveVehicle = save.vehicle
		ply.ParkourSave = save.parkour

		return true
	end

	net.Receive("Course_Practice", function(len, ply)
		local num = net.ReadUInt(10)

		if Course_Name == "" or ply.BuildMode or ply.BuildModePlaying or not ply:Alive() then return end
		if (ply.LastSpawnTime or 0) + 0.5 > CurTime() then return end
		if num > 0 and not CanPractice(num) then return end

		if ply:InVehicle() then ply:ExitVehicle() end

		ply:SetNW2Int("PracticeCP", num)
		ply:SetNW2Int("CPNum", 1)
		ply:Spawn()
	end)
end

if CLIENT then
	CreateClientConVar("Beatrun_FastStart", "0", true, true, language.GetPhrase("beatrun.convars.faststart"), 0, 1)

	net.Receive("Checkpoint_Hit", function()
		local timetaken = CurTime() - lastcptime
		local vspb = nil

		if pbtimes then
			vspb = timetaken - (pbtimes[CheckpointNumber] or 0)
		end

		table.insert(cptimes, timetaken)
		hook.Run("BeatrunCheckpoint", CheckpointNumber, timetaken, CurTime() - Course_StartTime)

		lastcptime = CurTime()
		CheckpointNumber = net.ReadUInt(10)

		if blinded then
			LocalPlayer():EmitSound("good.wav", 75, 75)
		end

		if not pbtimes or vspb == 0 then
			LocalPlayer():EmitSound("a_tt_cp_neutral.ogg")

			timecolor = color_neutral
			timetext = string.FormattedTime(math.abs(timetaken), "%02i:%02i:%03i")
		elseif vspb < 0 then
			LocalPlayer():EmitSound("a_tt_cp_positive.ogg")

			timecolor = color_positive
			timetext = "-" .. string.FormattedTime(math.abs(vspb), "%02i:%02i:%03i")
		else
			LocalPlayer():EmitSound("a_tt_cp_negative.ogg")

			timecolor = color_negative
			timetext = "+" .. string.FormattedTime(math.abs(vspb), "%02i:%02i:%03i")
		end

		if not LocalPlayer().BuildModePlaying and Beatrun_GetPractice(LocalPlayer()) == 0 then LocalPlayer():AddXP(5) end

		timealpha = 1000
	end)

	net.Receive("Checkpoint_Finish", function()
		local timetaken = CurTime() - lastcptime
		local totaltime = CurTime() - Course_StartTime
		local timestr = totaltime - pbtotal

		table.insert(cptimes, timetaken)
		hook.Run("BeatrunCheckpoint", CheckpointNumber, timetaken, totaltime)

		-- The course may differ from the saved one, so nothing is recorded
		if LocalPlayer().BuildModePlaying then
			CheckpointNumber = -1
			Course_EndTime = totaltime

			timetext = string.FormattedTime(totaltime, "%02i:%02i:%03i")
			timecolor = color_neutral
			timealpha = 1000

			LocalPlayer():EmitSound("a_tt_finish_positive.ogg")

			return
		end

		if Beatrun_GetPractice(LocalPlayer()) > 0 then
			local slower = pbtotal > 0 and timestr >= 0

			CheckpointNumber = -1
			Course_EndTime = totaltime

			timetext = (pbtotal == 0 and "" or slower and "+" or "-") .. string.FormattedTime(math.abs(timestr), "%02i:%02i:%03i")
			timecolor = pbtotal == 0 and color_neutral or slower and color_negative or color_positive
			timealpha = 1000

			LocalPlayer():EmitSound(slower and "a_tt_finish_negative.ogg" or "a_tt_finish_positive.ogg")

			return
		end

		LocalPlayer():AddXP(math.min(10 * CheckpointNumber, 100))

		CheckpointNumber = -1
		Course_EndTime = totaltime

		if blinded then
			LocalPlayer():EmitSound("reset.wav", 75, 75)
		end

		if pbtotal == 0 or totaltime < pbtotal then
			timetext = "-" .. string.FormattedTime(math.abs(timestr), "%02i:%02i:%03i")
			timecolor = color_positive

			LocalPlayer():EmitSound("a_tt_finish_positive.ogg")
			SaveCheckpointTime()
		else
			timetext = "+" .. string.FormattedTime(math.abs(timestr), "%02i:%02i:%03i")
			timecolor = color_negative

			LocalPlayer():EmitSound("a_tt_finish_negative.ogg")
		end

		hook.Run("BeatrunFinish", totaltime, table.Copy(cptimes), pbtimes, pbtotal)

		if CourseGhost:GetBool() then StopGhostRecording(pbtotal == 0, totaltime < pbtotal) end

		net.Start("Checkpoint_Finish")
			net.WriteFloat(totaltime)
		net.SendToServer()

		if Beatrun_SubmitCourseRecord then Beatrun_SubmitCourseRecord(totaltime, table.Copy(cptimes)) end

		timealpha = 1000
	end)
end

if SERVER then
	net.Receive("Checkpoint_Finish", function(len, ply)
		local svtime = ply.Course_FinishTime
		if not svtime then return end

		ply.Course_FinishTime = nil

		local tolerance = 0.1 + ply:Ping() / 1000
		local pb = net.ReadFloat()

		if pb ~= pb then pb = svtime end

		pb = math.Clamp(pb, svtime - tolerance, svtime + tolerance)

		if ply:GetNW2Float("PBTime") == 0 or pb < ply:GetNW2Float("PBTime") then
			ply:SetNW2Float("PBTime", pb)
		end
	end)
end

local finishcolor = Color(45, 45, 175, 100)

function FinishCourse(ply)
	if ply.BuildModePlaying then
		ply:SetNW2Int("CPNum", -1)

		net.Start("Checkpoint_Finish")
		net.Send(ply)

		timer.Simple(2, function()
			-- Unless the run was restarted
			if IsValid(ply) and ply.BuildModePlaying and ply:GetNW2Int("CPNum", 1) == -1 then BuildMode_Toggle(ply) end
		end)

		return
	end

	if Beatrun_GetPractice(ply) > 0 then
		ply:SetNW2Int("CPNum", -1)

		net.Start("Checkpoint_Finish")
		net.Send(ply)

		return
	end

	ply.Course_FinishTime = CurTime() - (ply.Course_StartTime or CurTime())

	ply:ScreenFade(SCREENFADE.IN, finishcolor, 0, 4)
	ply:DrawViewModel(false)

	net.Start("Checkpoint_Finish")
	net.Send(ply)

	if game.IsDedicated() then ply:AddXP(math.min(10 * table.Count(Checkpoints), 100)) end

	ply:SetNW2Int("CPNum", -1)

	timer.Simple(4, function()
		if IsValid(ply) then ply:DrawViewModel(true) end
	end)
end

local countdown = 0
local countdownalpha = 255

local countdowntext = {
	"#beatrun.checkpoints.countdown1",
	"#beatrun.checkpoints.countdown2",
	"#beatrun.checkpoints.countdown3"
}

local function StartCountdown()
	local CT = CurTime()
	local faststartmult = LocalPlayer():GetInfoNum("Beatrun_FastStart", 0) > 0 and 0.5 or 1

	if Course_GoTime <= CT then
		Course_GoTime = CT + 1 * faststartmult
		countdown = countdown + 1

		if countdown >= 3 then
			LocalPlayer():EmitSound("a_tt_cd_02.ogg")
			hook.Remove("Think", "StartCountdown")
			hook.Remove("StartCommand", "StartFreeze")
		else
			LocalPlayer():EmitSound("a_tt_cd_01.ogg")
		end
	end
end

local function StartCountdownHUD()
	local text = countdowntext[countdown] or ""

	surface.SetFont("DermaLarge")
	surface.SetTextColor(255, 255, 255, countdownalpha)

	local w, _ = surface.GetTextSize(text)

	surface.SetTextPos(ScrW() * 0.5 - w * 0.5, ScrH() * 0.3)
	surface.DrawText(text)

	if countdown >= 3 then
		countdownalpha = countdownalpha - FrameTime() * 250

		if countdownalpha <= 0 then
			hook.Remove("HUDPaint", "StartCountdownHUD")
		end
	end
end

function CourseHUD()
	if BuildMode or BeatrunUI.IsLargeWindowOpen() then return end

	local ply = LocalPlayer()
	local vp = ply:GetSmoothViewPunchAngles()
	local vpx = vp.x
	local vpz = vp.z
	local incourse = Course_Name ~= "" or ply.BuildModePlaying
	local totaltime = CheckpointNumber ~= -1 and math.max(0, CurTime() - Course_StartTime) or Course_EndTime

	if incourse then
		local text = string.FormattedTime(totaltime, "%02i:%02i:%03i")
		surface.SetFont("BeatrunHUD")

		local w, _ = surface.GetTextSize(text)

		surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.075 + vpz)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.SetTextColor(255, 255, 255, 255)
		surface.DrawText(text)
	end

	hudhidden = hudhidden or GetConVar("Beatrun_HUDHidden")

	if showspeedometer:GetBool() and hudhidden:GetInt() ~= 2 then
		local speed = 0

		local mode = speedometermode:GetInt()

		-- NOTE: Calculations that I found on Valve's wiki, under "Source Engine Scale Calculations"
		-- https://developer.valvesoftware.com/wiki/Dimensions_(Half-Life_2_and_Counter-Strike:_Source)#Source_Engine_Scale_Calculations
		if mode == 1 then -- km/h
			speed = math.Round(ply:GetVelocity():Length() * 0.068573863636364) -- 12069/176000
		elseif mode == 2 then -- mph
			speed = math.Round(ply:GetVelocity():Length() * 0.042613636363636) -- 15/352
		elseif mode == 3 then -- hu/h
			speed = math.Round(ply:GetVelocity():Length())
		end

		if speed < 10 then
			speed = "0" .. speed
		end

		local text = speed .. " " .. language.GetPhrase("beatrun.toolsmenu.hud.speedometermode" .. mode)
		surface.SetFont("BeatrunHUD")

		local w, _ = surface.GetTextSize(text)
		w = w or 0

		hudtextcolor = hudtextcolor or GetConVar("Beatrun_HUDTextColor")

		if hudtextcolor:GetString() ~= textcolorstring then
			textcolorstring = hudtextcolor:GetString()
			textcolor = string.ToColor(textcolorstring)
		end

		surface.SetDrawColor(255, 255, 255, 255)
		surface.SetTextColor(textcolor)
		surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.85 + vpz)
		surface.DrawText(text)

		if hudstats:GetBool() then
			local ang1 = ply:GetAimVector()
			ang1 = math.Round(ang1:Angle()[2] % 90, 0)
			surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.88 + vpz)
			surface.DrawText(ang1)

			surface.SetTextPos(ScrW() * 0.87 - w * 0.5 + vpx, ScrH() * 0.88 + vpz)
			surface.DrawText("Angle")

			surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.90 + vpz)
			surface.DrawText(ply:GetWallrun())
			surface.SetTextPos(ScrW() * 0.87 - w * 0.5 + vpx, ScrH() * 0.90 + vpz)
			surface.DrawText("Wall stat")

			if ply:UsingRH() then
				surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.92 + vpz)
				surface.DrawText(tostring(ply:GetActiveWeapon():GetQuakeJumping()))
				surface.SetTextPos(ScrW() * 0.89 - w * 0.5 + vpx, ScrH() * 0.92 + vpz)
				surface.DrawText("Quake")
			end

			surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.94 + vpz)
			if (ply:GetWallrunTime() - CurTime()) < 0 then
				surface.DrawText("0.00")
			else
				surface.DrawText(tostring(math.Round(ply:GetWallrunTime() - CurTime(), 2)))
			end

			surface.SetTextPos(ScrW() * 0.89 - w * 0.5 + vpx, ScrH() * 0.94 + vpz)
			surface.DrawText("Wallrun Time Remains")

			surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.96 + vpz)
			surface.DrawText(tostring(CurTime() < ply:GetWallrunTime()))

			surface.SetTextPos(ScrW() * 0.89 - w * 0.5 + vpx, ScrH() * 0.96 + vpz)
			surface.DrawText("Wallrunning")
		end
	end

	if incourse and pbtimes then
		local text = string.FormattedTime(pbtotal, "%02i:%02i:%03i")
		surface.SetFont("BeatrunHUD")

		local w, h = surface.GetTextSize(text)

		surface.SetTextPos(ScrW() * 0.85 - w * 0.5 + vpx, ScrH() * 0.075 + h + vpz)
		surface.SetTextColor(255, 255, 255, 125)
		surface.DrawText(text)
	end

	if timealpha > 0 then
		surface.SetFont("BeatrunHUD")

		local w, _ = surface.GetTextSize(timetext)
		w = w or 0

		timealpha = math.max(0, timealpha - FrameTime() * 250)
		timecolor.a = math.min(255, timealpha)

		surface.SetTextPos(ScrW() * 0.5 - w * 0.5 + vpx, ScrH() * 0.3 + vpz)
		surface.SetTextColor(timecolor)
		surface.DrawText(timetext)
	end
end

hook.Add("HUDPaint", "CourseHUD", CourseHUD)

local function StartFreeze(ply, cmd)
	cmd:ClearButtons()
	cmd:ClearMovement()
	cmd:SetMouseX(0)
	cmd:SetMouseY(0)
end

function SaveCheckpointTime()
	if Beatrun_RulesIgnored() then return end

	local times = util.TableToJSON(cptimes)
	local dir = "beatrun/times/" .. game.GetMap() .. "/"

	file.CreateDir(dir)
	file.Write(dir .. Course_ID .. ".txt", times)
end

function LoadCheckpointTime(id)
	local dir = "beatrun/times/" .. game.GetMap() .. "/"
	local times = file.Read(dir .. (id or Course_ID) .. ".txt")
	times = times and util.JSONToTable(times)

	return times or nil
end

function StartCourse(spawntime, practice)
	local faststartmult = LocalPlayer():GetInfoNum("Beatrun_FastStart", 0) > 0 and 0.5 or 1
	local testing = LocalPlayer().BuildModePlaying

	table.Empty(cptimes)

	pbtimes = not testing and LoadCheckpointTime() or nil
	pbtotal = 0

	if pbtimes then
		for i, v in pairs(pbtimes) do
			if i > practice then pbtotal = pbtotal + v end
		end
	end

	CheckpointNumber = practice + 1
	countdown = 0
	countdownalpha = 255
	Course_GoTime = spawntime
	-- PLAYER:Spawn holds the player for 0.1 seconds
	Course_StartTime = spawntime + (practice > 0 and 0.1 or 2 * faststartmult)
	lastcptime = Course_StartTime

	if (Course_Name ~= "" or testing) and not BuildMode and practice == 0 then
		hook.Add("Think", "StartCountdown", StartCountdown)
		hook.Add("HUDPaint", "StartCountdownHUD", StartCountdownHUD)
		hook.Add("StartCommand", "StartFreeze", StartFreeze)

		if CourseGhost:GetBool() and not testing then
			StopGhostReplay()
			StartGhostReplay()
			StopGhostRecording(false, false)
			StartGhostRecording()
		end
	else
		hook.Remove("Think", "StartCountdown")
		hook.Remove("HUDPaint", "StartCountdownHUD")
		hook.Remove("StartCommand", "StartFreeze")

		if practice > 0 then
			StopGhostReplay()
			StopGhostRecording(false, false)
		end
	end
end

hook.Add("BuildModeState", "StopCountdown", function(state)
	if not state then return end

	hook.Remove("Think", "StartCountdown")
	hook.Remove("HUDPaint", "StartCountdownHUD")
	hook.Remove("StartCommand", "StartFreeze")

	StopGhostReplay()
end)

net.Receive("BeatrunSpawn", function()
	local spawntime = net.ReadFloat()
	local testing = net.ReadBool()
	local practice = net.ReadUInt(10)

	hook.Run("BeatrunSpawn")

	if LocalPlayer().GetInfoNum then
		-- Loading a course ends a playtest without leaving it
		LocalPlayer().BuildModePlaying = testing

		StartCourse(spawntime, practice)
	end
end)
