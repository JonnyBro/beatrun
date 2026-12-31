local S, L = BeatrunUI.S, BeatrunUI.L

local SHOW_TIME = 20
local MAX_ROWS = 10

local color_faster = Color(0, 255, 0)
local color_slower = Color(255, 0, 0)
local color_muted = Color(200, 200, 200)

local result
local keyheld = true

local function TimeText(time)
	return string.FormattedTime(time, "%02i:%02i:%03i")
end

local function Difference(time, best)
	if not best then return "", color_muted end

	local difference = time - best

	return (difference < 0 and "-" or "+") .. TimeText(math.abs(difference)), difference < 0 and color_faster or color_slower
end

local function PickRows(splits, best)
	local rows = {}

	for i, time in ipairs(splits) do
		rows[i] = { num = i, time = time, best = best and best[i] }
	end

	if #rows <= MAX_ROWS then return rows end

	local function Weight(row) return row.best and math.abs(row.time - row.best) or best and 0 or row.time end

	table.sort(rows, function(a, b) return Weight(a) > Weight(b) end)

	for i = #rows, MAX_ROWS + 1, -1 do rows[i] = nil end

	table.sort(rows, function(a, b) return a.num < b.num end)

	return rows
end

local function ExtraLines(time, best, count)
	local lines = {}
	local ideal = Beatrun_IdealTime(count)

	if ideal and ideal < math.min(time, best or time) - 0.001 then table.insert(lines, { L("beatrun.finish.ideal"):format(TimeText(ideal)), color_muted }) end

	local medal = Beatrun_GetMedal(time, Course_AuthorTime)
	if medal then table.insert(lines, { L("beatrun.finish.medal"):format(L("beatrun.medal." .. BeatrunMedals[medal].id)), BeatrunMedals[medal].color }) end

	local nextmedal = math.min(medal or 5, Beatrun_GetMedal(best, Course_AuthorTime) or 5) - 1

	if Course_AuthorTime > 0 and nextmedal > 0 then
		local name = L("beatrun.medal." .. BeatrunMedals[nextmedal].id)

		table.insert(lines, { L("beatrun.finish.nextmedal"):format(name, TimeText(Beatrun_MedalTime(nextmedal, Course_AuthorTime))), color_muted })
	end

	return lines
end

hook.Add("BeatrunFinish", "FinishScreen", function(time, splits, best, besttime)
	result = {
		course = Course_ID,
		time = time,
		best = best and besttime,
		rows = PickRows(splits, best),
		count = #splits,
		extra = ExtraLines(time, best and besttime, #splits),
		hideat = CurTime() + SHOW_TIME
	}

	keyheld = true
end)

local function Hints()
	local hints = "[F4] " .. L("beatrun.finish.courses")
	if not LocalPlayer():UsingRH() then return hints end

	return "[" .. string.upper(input.LookupBinding("+reload") or "R") .. "] " .. L("beatrun.finish.restart") .. "   " .. hints
end

-- Polled: the client gets no PlayerButtonDown in singleplayer
local function CheckFreeplayKey()
	local down = input.IsKeyDown(KEY_BACKSPACE)
	local pressed = down and not keyheld

	keyheld = down

	if not pressed or gui.IsGameUIVisible() or gui.IsConsoleVisible() or LocalPlayer():IsTyping() or IsValid(vgui.GetKeyboardFocus()) then return end

	net.Start("Course_Stop")
	net.SendToServer()
end

hook.Add("HUDPaint", "FinishScreen", function()
	if not result then return end

	if CheckpointNumber ~= -1 or Course_ID ~= result.course or CurTime() > result.hideat then
		result = nil

		return
	end

	if BuildMode or BeatrunUI.IsLargeWindowOpen() or GetConVar("Beatrun_HUDHidden"):GetInt() > 1 then return end

	local canStop = LocalPlayer():IsSuperAdmin()
	if canStop then CheckFreeplayKey() end

	local pad, rowH = S(14), S(28)
	local trimmed = #result.rows < result.count
	local w = S(460)
	local h = pad * 2 + rowH * (#result.rows + #result.extra + 3 + (trimmed and 1 or 0) + (canStop and 1 or 0))
	local x, y = (ScrW() - w) / 2, ScrH() * 0.36
	local rowY = y + pad + rowH / 2

	local function Row(name, time, best, color)
		local text, textcolor = Difference(time, best)

		draw.SimpleText(name, "BeatrunHUD", x + pad, rowY, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		draw.SimpleText(TimeText(time), "BeatrunHUD", x + w * 0.6, rowY, color, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		draw.SimpleText(text, "BeatrunHUD", x + w - pad, rowY, textcolor, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)

		rowY = rowY + rowH
	end

	local function Line(text, color)
		draw.SimpleText(text, "BeatrunHUDSmall", x + w / 2, rowY, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

		rowY = rowY + rowH
	end

	surface.SetAlphaMultiplier(math.min(result.hideat - CurTime(), 1))

	surface.SetDrawColor(20, 20, 20, 200)
	surface.DrawRect(x, y, w, h)
	surface.SetDrawColor(20, 20, 20, 255)
	surface.DrawOutlinedRect(x, y, w, h)

	local record = result.best and result.time < result.best

	Line(L(record and "beatrun.finish.record" or "beatrun.finish.title"), record and color_faster or color_white)

	for _, row in ipairs(result.rows) do Row(row.num, row.time, row.best, color_muted) end

	if trimmed then Line(L("beatrun.finish.trimmed"):format(#result.rows, result.count), color_muted) end

	Row(L("beatrun.finish.total"), result.time, result.best, color_white)
	for _, line in ipairs(result.extra) do Line(line[1], line[2]) end

	Line(Hints(), color_muted)
	if canStop then Line("[BACKSPACE] " .. L("beatrun.coursesmenu.localpage.freeplay"), color_muted) end

	surface.SetAlphaMultiplier(1)
end)
