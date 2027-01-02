BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local PaintWindowBackground = UI.PaintWindowBackground
local MakeButton, MakeLabel = UI.MakeButton, UI.MakeLabel

local SettingsPanel
local lastPage, lastTab = "courses", nil

local function BuildSettingsPage()
	if not IsValid(SettingsPanel) then return end

	SettingsPanel:Clear()

	UI.BuildSettings(SettingsPanel)
end

-- The course started last on this map, until another one is running
local function BuildLastCourse(panel)
	local last = Courses.GetLastCourse()
	if not last or Course_Name ~= "" or BuildMode or not LocalPlayer():IsSuperAdmin() then return end

	local bar = Courses.MakeToolbar(panel)

	Courses.MakeRowButton(bar, "#beatrun.coursesmenu.start", "primary", function()
		if last.file then return Courses.StartLocalCourse(last.file) end

		Courses.StartOnlineCourse(last)
	end)

	local best, authortime = Courses.LocalTime(last.crc), tonumber(last.authorTime) or 0
	local nextmedal = best and (Beatrun_GetMedal(best, authortime) or #BeatrunMedals + 1) - 1 or 0

	if authortime > 0 and nextmedal > 0 then
		local text = L("beatrun.finish.nextmedal"):format(L("beatrun.medal." .. BeatrunMedals[nextmedal].id), Courses.FormatTime(Beatrun_MedalTime(nextmedal, authortime)))

		MakeLabel(bar, text, "BeatrunUISmall", CurrentTheme().text.muted):Dock(RIGHT)
	end

	local name = MakeLabel(bar, L("beatrun.coursesmenu.last"):format(last.name))
	name:Dock(FILL)

	Courses.AddMedal(name, last.crc, authortime)
end

-- What's going on now and what can be done with it
local function BuildNowBar(panel)
	local bar = Courses.MakeToolbar(panel)
	bar:Dock(BOTTOM)

	local state

	local function IsEdited() return GetGlobal2Int("BREditSeq") ~= GetGlobal2Int("BRCleanSeq") end

	local function State()
		return string.format("%s %s %s %s", Course_Name, tostring(BuildMode), IsEdited(), LocalPlayer():GetNW2Bool("BRCanBuild"))
	end

	local function Rebuild()
		state = State()

		bar:Clear()

		local isSuperAdmin = LocalPlayer():IsSuperAdmin()
		local running = Course_Name ~= ""
		local status = BuildMode and L("beatrun.coursesmenu.localpage.buildmode") or running and Course_Name or L("beatrun.coursesmenu.localpage.freeplay")

		if isSuperAdmin or LocalPlayer():GetNW2Bool("BRCanBuild") then
			Courses.MakeRowButton(bar, "#beatrun.coursesmenu.localpage.buildmode", "secondary", function()
				LocalPlayer():ConCommand("beatrun_buildmode")
				if IsValid(Courses.Frame) then Courses.Frame:Close() end
			end)

			if running or BuildMode or IsEdited() then
				Courses.MakeRowButton(bar, "#beatrun.coursesmenu.localpage.savecourse", "secondary", function() Courses.OpenCourseSaveMenu() end)
			end
		end

		if running and isSuperAdmin then
			Courses.MakeRowButton(bar, "#beatrun.coursesmenu.localpage.freeplay", "secondary", function()
				if CourseGhost:GetBool() then StopGhostRecording(false, false) end
				net.Start("Course_Stop")
				net.SendToServer()
			end)
		end

		MakeLabel(bar, L("beatrun.coursesmenu.now") .. ": " .. status):Dock(FILL)
	end

	bar.Think = function()
		if state ~= State() then Rebuild() end
	end

	Rebuild()
end

-- Returns the function that shows the selected list again
local function BuildCoursesChrome(panel)
	BuildLastCourse(panel)
	BuildNowBar(panel)

	local tabs = UI.MakeTabBar(panel)
	local lists = {}

	local content = vgui.Create("DPanel", panel)
	content:Dock(FILL)
	content.Paint = nil

	local function AddList(key, label, builder)
		local listPanel = vgui.Create("DPanel", content)
		listPanel:Dock(FILL)
		listPanel:SetPaintBackground(false)
		listPanel:SetVisible(false)

		lists[key] = listPanel

		tabs:AddTab(key, label, function()
			lastTab = key

			for other, list in pairs(lists) do list:SetVisible(other == key) end

			builder()
		end)

		return listPanel
	end

	Courses.BrowsePanel = AddList("online", "#beatrun.coursesmenu.onlinepage", Courses.BuildOnlinePage)
	Courses.LocalPanel = AddList("local", "#beatrun.coursesmenu.localpage", Courses.BuildLocalPage)
	Courses.AutosavePanel = AddList("autosaves", "#beatrun.coursesmenu.localpage.autosaves", Courses.BuildAutosavePage)
	Courses.PracticePanel = AddList("practice", "#beatrun.coursesmenu.practice", Courses.BuildPracticePage)

	Courses.BuildOnlineChrome(Courses.BrowsePanel)

	-- An empty list is useless, so new players start with the database
	tabs.active = lastTab or #file.Find(Courses.CoursesPath() .. "*.txt", "DATA") > 0 and "local" or "online"

	return function() tabs:Select(tabs.active) end
end

local function OpenMenu(startPage)
	if IsValid(Courses.Frame) then Courses.Frame:Remove() end

	local headerH = S(36)

	Courses.Frame = vgui.Create("DFrame")
	Courses.Frame:SetTitle("")
	Courses.Frame:SetSize(math.min(ScrW() * 0.9, S(1600)), math.min(ScrH() * 0.9, S(960)))
	Courses.Frame:Center()
	Courses.Frame:DockPadding(1, headerH, 1, 1)
	Courses.Frame:ShowCloseButton(false)
	Courses.Frame:MakePopup()
	Courses.Frame.Paint = function(self, w, h)
		local theme = CurrentTheme()
		local radius = S(theme.radius)

		PaintWindowBackground(self, w, h)
		draw.RoundedBoxEx(radius, 0, 0, w, headerH, theme.header, true, true, false, false)

		if theme.outline then
			surface.SetDrawColor(theme.border)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
		end

		draw.SimpleText("★ BEATRUN", "BeatrunUI", S(14), headerH / 2, theme.text.primary, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

		local ply = LocalPlayer()

		if IsValid(ply) and ply.GetLevel then
			local right = w - headerH - S(14)
			local barW = S(120)
			draw.SimpleText(L("beatrun.hud.lvl"):format(ply:GetLevel()) .. " | " .. ply:Nick(), "BeatrunUISmall", right - barW - S(12), headerH / 2, theme.text.primary, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			surface.SetDrawColor(theme.panels.secondary)
			surface.DrawRect(right - barW, headerH / 2 - S(2), barW, S(4))
			surface.SetDrawColor(theme.text.primary)
			surface.DrawRect(right - barW, headerH / 2 - S(2), barW * math.Clamp(ply:GetLevelRatio(), 0, 1), S(4))
		end
	end

	local close = MakeButton(Courses.Frame, "X", "close")
	close:SetSize(headerH, headerH)
	close:SetPos(Courses.Frame:GetWide() - headerH, 0)
	close.DoClick = function() if IsValid(Courses.Frame) then Courses.Frame:Close() end end

	local tabBar = vgui.Create("DPanel", Courses.Frame)
	tabBar:SetTall(S(40))
	tabBar:Dock(TOP)
	tabBar:DockPadding(S(12), 0, S(12), 0)
	tabBar.Paint = function(self, w, h)
		local theme = CurrentTheme()
		surface.SetDrawColor(theme.border)
		surface.DrawLine(0, h - 1, w, h - 1)
	end

	local content = vgui.Create("DPanel", Courses.Frame)
	content:Dock(FILL)
	content.Paint = nil

	local pages = {}
	local activePage

	local function SelectPage(key)
		local page = pages[key] or pages.courses
		activePage = page
		lastPage = key

		for _, p in pairs(pages) do
			p.panel:SetVisible(p == page)
		end

		page.builder()
	end

	local function AddPage(key, label, builder)
		local panel = vgui.Create("DPanel", content)
		panel:Dock(FILL)
		panel:SetPaintBackground(false)
		panel:SetVisible(false)

		local tab = vgui.Create("DButton", tabBar)
		tab:SetText(string.upper(L(label)))
		tab:SetFont("BeatrunUISmall")
		tab:SetCursor("hand")
		tab:Dock(LEFT)
		tab:SizeToContentsX(S(28))

		local page = {
			panel = panel,
			builder = builder
		}

		tab.Paint = function(self, w, h)
			local theme = CurrentTheme()
			local active = activePage == page

			self:SetTextColor(active and theme.text.primary or self:IsHovered() and theme.accent or theme.text.muted)

			if active then
				surface.SetDrawColor(theme.accent)
				surface.DrawRect(0, h - S(3), w, S(3))
			end
		end

		tab.DoClick = function() if activePage ~= page then SelectPage(key) end end
		pages[key] = page

		return panel
	end

	local coursesPanel = AddPage("courses", "#beatrun.toolsmenu.courses.name")
	pages.courses.builder = BuildCoursesChrome(coursesPanel)

	local gamemodesPanel = AddPage("gamemodes", "#beatrun.toolsmenu.gamemodes.name")
	pages.gamemodes.builder = function() UI.BuildGamemodes(gamemodesPanel, function() if IsValid(Courses.Frame) then Courses.Frame:Close() end end) end

	Courses.ProfilePanel = AddPage("profile", "#beatrun.coursesmenu.profilepage", Courses.BuildProfilePage)
	SettingsPanel = AddPage("settings", "#beatrun.coursesmenu.settings", BuildSettingsPage)
	timer.Simple(0, function() if IsValid(Courses.Frame) then SelectPage(startPage or lastPage) end end)
end

BeatrunUI.OpenCourseSave = Courses.OpenCourseSaveMenu
BeatrunUI.OpenMenu = OpenMenu

function OpenDBMenu()
	OpenMenu()
end

concommand.Add("beatrun_coursesmenu", OpenDBMenu)
