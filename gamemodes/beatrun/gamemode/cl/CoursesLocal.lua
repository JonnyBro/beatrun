BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local MakeLabel, MakeTitle = UI.MakeLabel, UI.MakeTitle
local MakeScroll = UI.MakeScroll

local currentMap = game.GetMap()

local function MoveCourseFile(path, mapName, filename)
	local newPath, dir = Courses.CourseFilePath(mapName, string.StripExtension(filename))

	if newPath then file.CreateDir(dir) end

	if not newPath or file.Exists(newPath, "DATA") or not file.Rename(path, newPath) then
		return BeatrunUI.Notify("#beatrun.coursesmenu.move.failed", NOTIFY_ERROR, 5)
	end

	BeatrunUI.Notify(L("beatrun.coursesmenu.move.success"):format(newPath), NOTIFY_GENERIC, 6)
	Courses.BuildLocalPage()
end

local function ConvertCourseFile(path, course)
	local json = Beatrun_EncodeCourse({ name = course.name, map = currentMap, addons = Beatrun_FindAddons(course) }, course.inner)

	if not file.Write(path, util.Compress(json)) then
		return BeatrunUI.Notify("#beatrun.coursesmenu.notification.save.failed", NOTIFY_ERROR, 5)
	end

	BeatrunUI.Notify("#beatrun.coursesmenu.convert.success", NOTIFY_GENERIC, 5)
	Courses.BuildLocalPage()
end

function Courses.CoursesPath() return string.format("beatrun/courses/%s/", currentMap) end

local function ReadCourseFile(filename)
	local raw = file.Read(Courses.CoursesPath() .. filename, "DATA")
	local course, id = Beatrun_DecodeCourse(raw and (util.Decompress(raw) or raw))
	if not course or not isstring(course.name) then return end

	local otherMap = isstring(course.map) and string.lower(course.map) ~= string.lower(currentMap) and course.map or nil

	return course, id, raw, otherMap
end

-- filename is relative to the folder of the map, autosaves are in autosave/
function Courses.StartLocalCourse(filename, edit)
	local course, id, raw, otherMap = ReadCourseFile(filename)
	if not course then return BeatrunUI.Notify("#beatrun.coursesmenu.localpage.broken", NOTIFY_ERROR, 5) end

	local function Load()
		Courses.databaseCourseCode = nil
		Courses.localCourseFile = filename

		-- Files saved from the database are named after the course code
		local code = string.upper(string.StripExtension(filename))
		if string.match(code, "^%w+%-[%w%-]*%w$") then Courses.RememberCourseCode(code, raw) end

		if not edit then Courses.SetLastCourse({ file = filename, name = course.name, crc = id, authorTime = course.authortime }) end

		LoadCourse(filename, edit)

		if IsValid(Courses.Frame) then Courses.Frame:Close() end
	end

	local function Ask() Courses.AskAddons(course.addons, Load) end

	if not otherMap then return Ask() end

	Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", Ask)
end

local function Count(list) return istable(list) and #list or 0 end

local function MakeLocalItem(filename, isAutosave)
	local course, id, _, otherMap = ReadCourseFile(filename)
	local path = Courses.CoursesPath() .. filename
	local isAdmin = LocalPlayer():IsSuperAdmin()
	local saved = os.date("%Y-%m-%d %H:%M:%S", file.Time(path, "DATA"))
	local name = not course and filename or isAutosave and saved or course.name
	local time = course and Courses.LocalTime(id)

	local function Delete()
		Courses.OpenConfirmPopup("#beatrun.coursesmenu.delete", "#beatrun.coursesmenu.delete.confirm", function()
			if file.Delete(path, "DATA") ~= false then (isAutosave and Courses.BuildAutosavePage or Courses.BuildLocalPage)() end
		end, true)
	end

	local function Upload()
		Courses.OpenConfirmPopup("#beatrun.coursesmenu.upload", "#beatrun.coursesmenu.upload.confirm", function() Courses.UploadCourseFile(path) end)
	end

	local function More()
		local options = {}

		if otherMap then
			table.insert(options, { "#beatrun.coursesmenu.move", function() MoveCourseFile(path, otherMap, filename) end })
		elseif course and course.version == 1 then
			table.insert(options, { "#beatrun.coursesmenu.convert", function() Courses.OpenConfirmPopup("#beatrun.coursesmenu.convert", "#beatrun.coursesmenu.convert.confirm", function() ConvertCourseFile(path, course) end) end })
		end

		table.insert(options, { "#beatrun.coursesmenu.delete", Delete })

		Courses.OpenMoreMenu(options)
	end

	return {
		id = filename,
		name = name,
		note = not course and L("beatrun.coursesmenu.localpage.unreadable") or otherMap or time and Courses.FormatTime(time) or nil,
		medalid = course and id,
		authortime = course and course.authortime,
		broken = not course,
		build = function(details)
			local rows = {}
			local buttons = { { text = "#beatrun.coursesmenu.edit", style = "secondary", enabled = course ~= nil and isAdmin, onClick = function() Courses.StartLocalCourse(filename, true) end } }

			if course then
				Courses.AddLocalTime(rows, id, course.authortime)

				if tonumber(course.authortime) then table.insert(rows, { "authortime", Courses.FormatTime(tonumber(course.authortime)) }) end

				table.insert(rows, { "checkpoints", tostring(Count(course.cps)) })
				table.insert(rows, { "objects", tostring(Count(course.props) + Count(course.entities) + Count(course.spawnables)) })

				local speed = tonumber(course.speed) or 0
				if speed > 0 then table.insert(rows, { "speed", tostring(speed) }) end
			end

			table.insert(rows, { "saved", saved })
			table.insert(rows, { "file", string.GetFileFromFilename(filename) })

			if isAutosave then
				table.insert(buttons, { text = "#beatrun.coursesmenu.delete", style = "danger", onClick = Delete })
			else
				table.insert(buttons, { text = "#beatrun.coursesmenu.upload", style = "secondary", enabled = course ~= nil and not otherMap, onClick = Upload })
				table.insert(buttons, { text = "#beatrun.coursesmenu.more", style = "secondary", onClick = More })
			end

			Courses.ShowDetails(details, {
				course = { mapName = otherMap or currentMap },
				name = name,
				id = course and id,
				authortime = course and course.authortime,
				warning = not course and "#beatrun.coursesmenu.localpage.broken" or otherMap and L("beatrun.coursesmenu.codepage.wrongmap"):format(otherMap, currentMap) or nil,
				start = { enabled = course ~= nil and isAdmin, onClick = function() Courses.StartLocalCourse(filename) end },
				buttons = buttons,
				rows = rows
			})
		end
	}
end

local function BuildFilesPage(panel, state, files, isAutosave, empty)
	if not IsValid(panel) then return end

	panel:Clear()

	local browser = Courses.MakeBrowser(panel, state)
	if #files == 0 then return browser:SetMessage(empty) end

	local items = {}

	for _, filename in ipairs(files) do table.insert(items, MakeLocalItem((isAutosave and "autosave/" or "") .. filename, isAutosave)) end

	browser:SetItems(items)
end

local localState, autosaveState = {}, {}

function Courses.BuildLocalPage()
	BuildFilesPage(Courses.LocalPanel, localState, file.Find(Courses.CoursesPath() .. "*.txt", "DATA") or {}, false, "#beatrun.coursesmenu.localpage.nosavedcourses")
end

function Courses.BuildAutosavePage()
	BuildFilesPage(Courses.AutosavePanel, autosaveState, file.Find(Courses.CoursesPath() .. "autosave/*.txt", "DATA", "namedesc") or {}, true, "#beatrun.coursesmenu.localpage.noautosaves")
end

-- Practice
local function StartPractice(num)
	net.Start("Course_Practice")
		net.WriteUInt(num, 10)
	net.SendToServer()

	if IsValid(Courses.Frame) then Courses.Frame:Close() end
end

function Courses.BuildPracticePage()
	if not IsValid(Courses.PracticePanel) then return end

	Courses.PracticePanel:Clear()

	local body = Courses.MakeBody(Courses.PracticePanel)
	MakeTitle(body, "#beatrun.coursesmenu.practice")

	local count = table.Count(Checkpoints)

	if Course_Name == "" or count < 2 or BuildMode or LocalPlayer().BuildModePlaying then
		return Courses.MakeMessage(body, "#beatrun.coursesmenu.practice.unavailable")
	end

	Courses.MakeMessage(body, "#beatrun.coursesmenu.practice.hint"):DockMargin(0, 0, 0, S(12))

	if Beatrun_GetPractice(LocalPlayer()) > 0 then
		local row = Courses.MakeRow(body, 56)
		Courses.MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() StartPractice(0) end)
		MakeLabel(row, "#beatrun.coursesmenu.practice.fullrun"):Dock(FILL)
	end

	local scroll = MakeScroll(body)
	local times = LoadCheckpointTime() or {}

	for num = 1, count - 1 do
		local row = Courses.MakeRow(scroll, 64)
		Courses.MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() StartPractice(num) end)

		MakeLabel(row, L("beatrun.buildmode.checkpoint"):format(num)):Dock(TOP)

		if times[num + 1] then
			MakeLabel(row, L("beatrun.coursesmenu.practice.best"):format(Courses.FormatTime(times[num + 1])), "BeatrunUISmall", CurrentTheme().text.muted):Dock(TOP)
		end
	end
end
