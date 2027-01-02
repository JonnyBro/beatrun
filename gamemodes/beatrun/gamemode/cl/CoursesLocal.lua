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

local function AddLocalCourses(scroll, path, files, isAutosave)
	for _, filename in ipairs(files) do
		local raw = file.Read(path .. filename, "DATA")
		local data = raw and (util.Decompress(raw) or raw)
		local course, courseid = Beatrun_DecodeCourse(data)
		local isReadable = course ~= nil and isstring(course.name)
		local otherMap = isReadable and isstring(course.map) and string.lower(course.map) ~= string.lower(currentMap) and course.map or nil
		local row = Courses.MakeRow(scroll, 64)
		local canLoad = isReadable and LocalPlayer():IsSuperAdmin()

		local function Load(edit)
			Courses.databaseCourseCode = nil
			Courses.localCourseFile = filename

			-- Files saved from the database are named after the course code
			local code = string.upper(string.StripExtension(filename))
			if string.match(code, "^%w+%-[%w%-]*%w$") then Courses.RememberCourseCode(code, raw) end

			LoadCourse(filename, edit)

			if IsValid(Courses.Frame) then Courses.Frame:Close() end
		end

		local function AskLoad(edit)
			local function Ask() Courses.AskAddons(course.addons, function() Load(edit) end) end

			if not otherMap then return Ask() end

			Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", Ask)
		end

		Courses.MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() AskLoad() end):SetEnabled(canLoad)
		Courses.MakeRowButton(row, "#beatrun.coursesmenu.edit", "secondary", function() AskLoad(true) end):SetEnabled(canLoad)

		if otherMap and not isAutosave then
			Courses.MakeRowButton(row, "#beatrun.coursesmenu.move", "secondary", function() MoveCourseFile(path .. filename, otherMap, filename) end)
		elseif not isAutosave then
			local uploadBtn = Courses.MakeRowButton(row, "#beatrun.coursesmenu.upload", "secondary", function() Courses.OpenConfirmPopup("#beatrun.coursesmenu.upload", "#beatrun.coursesmenu.upload.confirm", function() Courses.UploadCourseFile(path .. filename) end) end)
			uploadBtn:SetEnabled(isReadable)

			if isReadable and course.version == 1 then
				Courses.MakeRowButton(row, "#beatrun.coursesmenu.convert", "secondary", function() Courses.OpenConfirmPopup("#beatrun.coursesmenu.convert", "#beatrun.coursesmenu.convert.confirm", function() ConvertCourseFile(path .. filename, course) end) end)
			end
		end

		Courses.MakeRowButton(row, "#beatrun.coursesmenu.delete", "danger", function() Courses.OpenConfirmPopup("#beatrun.coursesmenu.delete", "#beatrun.coursesmenu.delete.confirm", function() if file.Delete(path .. filename, "DATA") ~= false then (isAutosave and Courses.BuildAutosavePage or Courses.BuildLocalPage)() end end, true) end)

		local name = MakeLabel(row, isReadable and course.name or "#beatrun.coursesmenu.localpage.broken", "BeatrunUI", isReadable and CurrentTheme().text.primary or CurrentTheme().text.muted)
		name:Dock(TOP)
		if course then Courses.AddMedal(name, courseid, course.authortime) end

		local id = MakeLabel(row, isAutosave and os.date("%Y-%m-%d %H:%M", tonumber(string.match(filename, "%d+"))) or string.upper(string.StripExtension(filename)), "BeatrunUISmall", CurrentTheme().text.muted)
		id:Dock(TOP)

		if otherMap then
			id:SetText(L("beatrun.coursesmenu.codepage.wrongmap"):format(otherMap, currentMap))
			id:SetTextColor(CurrentTheme().buttons.danger.t)
		end
	end
end

function Courses.CoursesPath() return string.format("beatrun/courses/%s/", currentMap) end

function Courses.BuildLocalPage()
	if not IsValid(Courses.LocalPanel) then return end

	Courses.LocalPanel:Clear()

	local body = Courses.MakeBody(Courses.LocalPanel)
	MakeTitle(body, L("beatrun.coursesmenu.localpage.savedcourses"):format(currentMap))

	local scroll = MakeScroll(body)
	local files = file.Find(Courses.CoursesPath() .. "*.txt", "DATA") or {}
	if #files == 0 then return Courses.MakeMessage(scroll, "#beatrun.coursesmenu.localpage.nosavedcourses") end

	AddLocalCourses(scroll, Courses.CoursesPath(), files)
end

function Courses.BuildAutosavePage()
	if not IsValid(Courses.AutosavePanel) then return end

	Courses.AutosavePanel:Clear()

	local body = Courses.MakeBody(Courses.AutosavePanel)
	MakeTitle(body, "#beatrun.coursesmenu.localpage.autosaves")

	local scroll = MakeScroll(body)
	local files = file.Find(Courses.CoursesPath() .. "autosave/*.txt", "DATA", "namedesc") or {}
	if #files == 0 then return Courses.MakeMessage(scroll, "#beatrun.coursesmenu.localpage.noautosaves") end

	-- LoadCourse looks for files in the folder of the map
	for i, filename in ipairs(files) do files[i] = "autosave/" .. filename end

	AddLocalCourses(scroll, Courses.CoursesPath(), files, true)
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
			MakeLabel(row, L("beatrun.coursesmenu.practice.best"):format(string.FormattedTime(times[num + 1], "%02i:%02i:%03i")), "BeatrunUISmall", CurrentTheme().text.muted):Dock(TOP)
		end
	end
end
