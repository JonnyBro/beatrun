BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local MakeWindow, MakeLabel = UI.MakeWindow, UI.MakeLabel
local MakeTextEntry, StyleCheckBox = UI.MakeTextEntry, UI.StyleCheckBox

local currentMap = game.GetMap()

local function WrapText(text, font, width)
	surface.SetFont(font)

	local lines, line = {}, ""

	for word in string.gmatch(text, "%S+") do
		local candidate = line == "" and word or line .. " " .. word

		if line ~= "" and surface.GetTextSize(candidate) > width then
			table.insert(lines, line)
			line = word
		else
			line = candidate
		end
	end

	if line ~= "" then table.insert(lines, line) end

	return lines
end

local function ShowCourseSaveMenu(data, warnings)
	local frame = Courses.CreatePopup("#beatrun.coursesmenu.localpage.savecourse", 460, 400)
	local hasKey = Courses.GetToken() ~= nil
	local padL, padT, padR, padB = frame:GetDockPadding()
	local width = frame:GetWide() - padL - padR
	local items = {}

	local function Add(panel, gap)
		table.insert(items, { panel = panel, gap = gap or 0 })

		return panel
	end

	local function Section(text, first)
		Add(MakeLabel(frame, "// " .. string.upper(L(text)), "BeatrunUISmall", CurrentTheme().text.muted), first and 0 or S(14))
	end

	local function Check(text)
		local check = vgui.Create("DCheckBoxLabel", frame)
		check:SetText(text)
		check:SetFont("BeatrunUISmall")
		check:SetTextColor(CurrentTheme().text.primary)
		check:SetTall(S(20))
		check.Button:SetSize(S(18), S(18))

		StyleCheckBox(check.Button)

		return Add(check, S(6))
	end

	local function Text(text, color, gap)
		local labels = {}

		for i, line in ipairs(WrapText(L(text), "BeatrunUISmall", width)) do
			table.insert(labels, Add(MakeLabel(frame, line, "BeatrunUISmall", color), i == 1 and gap or S(2)))
		end

		return labels
	end

	Section("#beatrun.coursesmenu.save.name", true)

	local entry = Add(MakeTextEntry(frame, "#beatrun.coursesmenu.save.placeholder"), S(6))
	entry:SetText(Course_Name or "")

	Section("#beatrun.coursesmenu.save.speed")

	local speedCheck = Check("#beatrun.coursesmenu.save.maxspeedlock")
	speedCheck:SetValue(Course_Speed and Course_Speed > 0)

	local slider = Add(UI.MakeSlider(frame), S(4))
	slider:SetMin(325)
	slider:SetMax(1000)
	slider:SetDecimals(0)
	slider:SetValue(Course_Speed and Course_Speed > 0 and Course_Speed or 325)

	local function UpdateSlider()
		local on = speedCheck:GetChecked()

		slider:SetMouseInputEnabled(on)
		slider:SetAlpha(on and 255 or 80)
	end

	speedCheck.OnChange = UpdateSlider
	UpdateSlider()

	local localDir = "beatrun/courses/" .. currentMap .. "/"
	local localNames = {}

	for _, filename in ipairs(file.Find(localDir .. "*.txt", "DATA") or {}) do
		local raw = file.Read(localDir .. filename, "DATA")
		local json = raw and (util.Decompress(raw) or raw)
		local course = Beatrun_DecodeCourse(json)

		if course and isstring(course.name) then localNames[filename] = string.lower(string.Trim(course.name)) end
	end

	local loadedFile = Course_Name ~= "" and Courses.localCourseFile and localNames[Courses.localCourseFile] and Courses.localCourseFile or nil

	local function FindOldFile()
		local name = string.lower(string.Trim(entry:GetValue()))
		local match

		if name ~= "" then
			for filename, courseName in SortedPairs(localNames) do
				if courseName == name and (not match or filename == loadedFile) then match = filename end
			end
		end

		if match then return match, true end

		return loadedFile, false
	end

	Section("#beatrun.coursesmenu.save.database")

	local uploadCheck = Check(hasKey and "#beatrun.coursesmenu.save.upload" or "#beatrun.coursesmenu.save.uploadnokey")
	local updateCheck = Check("#beatrun.coursesmenu.save.update")

	for _, check in ipairs({ uploadCheck, updateCheck }) do
		check:SetMouseInputEnabled(hasKey)
		check:SetAlpha(hasKey and 255 or 80)
	end

	local codeEntry = Add(MakeTextEntry(frame, "#beatrun.coursesmenu.save.updatecode"), S(6))
	codeEntry:SetText(Course_Name ~= "" and Courses.databaseCourseCode or "")

	local updateWarning = Text("#beatrun.coursesmenu.save.updatewarning", CurrentTheme().accent, S(6))
	local updateOnly = { codeEntry, unpack(updateWarning) }
	local Relayout

	Section("#beatrun.coursesmenu.save.summary")
	Text(L("beatrun.coursesmenu.save.counts"):format(#data.props, #data.entities, #data.cps, #data.spawnables), CurrentTheme().text.primary, 0)

	if #data.cps == 0 then Text("#beatrun.coursesmenu.save.nocheckpoints", CurrentTheme().accent, S(6)) end

	for _, warning in ipairs(warnings) do
		Text(L("beatrun.coursesmenu.save.warning." .. warning[1]):format(warning[2]), CurrentTheme().accent, S(6))
	end

	local function UpdateDatabaseOptions()
		local updating = hasKey and updateCheck:GetChecked()

		for _, panel in ipairs(updateOnly) do panel:SetVisible(updating) end

		Relayout()
	end

	uploadCheck.OnChange = function(_, value)
		if value then updateCheck:SetChecked(false) end

		UpdateDatabaseOptions()
	end

	updateCheck.OnChange = function(_, value)
		if value then uploadCheck:SetChecked(false) end

		UpdateDatabaseOptions()
	end

	local function Finish(name, speed, updateCode, upload, replaceFile)
		SaveCourse(name, speed, function(saved)
			if not saved then return end

			local path = localDir .. saved .. ".txt"

			BeatrunUI.Notify(L("beatrun.coursesmenu.notification.save.success"):format(path), NOTIFY_GENERIC, 6)

			if replaceFile and replaceFile ~= saved .. ".txt" then file.Delete(localDir .. replaceFile, "DATA") end

			Courses.localCourseFile = saved .. ".txt"

			if IsValid(Courses.LocalPanel) then Courses.BuildLocalPage() end

			if updateCode then
				Courses.UpdateOnlineCourse(path, updateCode)
			elseif upload then
				Courses.UploadCourseFile(path)
			end
		end)
	end

	local function AskReplace(oldFile, sameName, onChoice)
		local ask = MakeWindow("#beatrun.coursesmenu.save.exists.title", S(520), S(230))

		local function Choose(replace)
			ask:Remove()
			onChoice(replace)
		end

		Courses.MakePopupButtons(ask, {
			{ text = "#beatrun.coursesmenu.save.exists.replace", style = "danger", onClick = function() Choose(true) end },
			{ text = "#beatrun.coursesmenu.save.exists.keep", style = "secondary", onClick = function() Choose(false) end },
			{ text = "#beatrun.misc.cancel", style = "secondary", onClick = function() ask:Remove() end }
		})

		local message = sameName and L("beatrun.coursesmenu.save.exists.samename"):format(string.Trim(entry:GetValue()), oldFile) or L("beatrun.coursesmenu.save.exists.loaded"):format(oldFile)

		Courses.MakePopupMessage(ask, message)
	end

	local function Save()
		local name = string.Trim(entry:GetValue())
		if name == "" then return entry:RequestFocus() end

		local updateCode = hasKey and updateCheck:GetChecked() and string.upper(string.Trim(codeEntry:GetValue())) or nil
		if updateCode == "" then return codeEntry:RequestFocus() end

		local speed = speedCheck:GetChecked() and math.floor(slider:GetValue()) or nil
		local upload = hasKey and uploadCheck:GetChecked()
		local oldFile, sameName = FindOldFile()

		if not oldFile then
			Courses.ClosePopup()

			return Finish(name, speed, updateCode, upload)
		end

		AskReplace(oldFile, sameName, function(replace)
			Courses.ClosePopup()
			Finish(name, speed, updateCode, upload, replace and oldFile)
		end)
	end

	entry.OnEnter = Save

	local buttons = Courses.MakePopupButtons(frame, {
		{ text = "#beatrun.coursesmenu.save", style = "primary", onClick = Save },
		{ text = "#beatrun.misc.cancel", style = "secondary", onClick = Courses.ClosePopup }
	})
	buttons:Dock(NODOCK)
	Add(buttons, S(18))

	Relayout = function()
		local y = padT

		for _, item in ipairs(items) do
			if item.panel:IsVisible() then
				y = y + item.gap

				item.panel:SetPos(padL, y)
				item.panel:SetWide(width)

				y = y + item.panel:GetTall()
			end
		end

		frame:SetTall(y + padB)
		frame:Center()
	end

	UpdateDatabaseOptions()

	entry:RequestFocus()
	entry:SetCaretPos(#entry:GetValue())
end

function Courses.OpenCourseSaveMenu()
	RequestCourse("", 0, function(json, warnings) ShowCourseSaveMenu(Beatrun_DecodeCourse(json), warnings) end)
end
