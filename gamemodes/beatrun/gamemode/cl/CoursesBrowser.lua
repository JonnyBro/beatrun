BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local MakeButton, MakeLabel, MakeScroll = UI.MakeButton, UI.MakeLabel, UI.MakeScroll

-- A list on the left and the selected item on the right. state.selected keeps the selection while the page is rebuilt,
-- header(left) can add panels above and below the list.
-- An item is { id, name, note, medalid, authortime, broken, build = function(details) end }
function Courses.MakeBrowser(parent, state, header)
	local details = vgui.Create("DPanel", parent)
	details:SetWide(S(560))
	details:Dock(RIGHT)
	details:DockPadding(S(20), S(16), S(20), S(16))
	details.Paint = function(_, _, h)
		surface.SetDrawColor(CurrentTheme().border)
		surface.DrawLine(0, 0, 0, h)
	end

	local left = vgui.Create("DPanel", parent)
	left:Dock(FILL)
	left.Paint = nil

	if header then header(left) end

	local scroll = MakeScroll(left)
	scroll:DockMargin(S(12), S(8), S(4), S(8))

	local browser = { list = scroll, details = details }

	function browser:SetMessage(text, color)
		scroll:Clear()
		details:Clear()
		details.shown = nil

		Courses.MakeMessage(scroll, text, color):DockMargin(S(10), S(8), S(10), 0)
	end

	local function Select(item)
		state.selected = item.id
		details.shown = item.id

		item.build(details)
	end

	local function AddRow(item)
		local theme = CurrentTheme()
		local onClick = function() if details.shown ~= item.id then Select(item) end end

		local row = scroll:Add("DButton")
		row:SetText("")
		row:SetTall(S(42))
		row:Dock(TOP)
		row:DockMargin(0, 0, S(8), 0)
		row:DockPadding(S(14), 0, S(12), 0)
		row.DoClick = onClick

		row.Paint = function(self, w, h)
			local colors = CurrentTheme()
			local selected = details.shown == item.id

			if selected or self:IsHovered() or self:IsChildHovered() then
				surface.SetDrawColor(selected and colors.secondary or colors.panels.secondary)
				surface.DrawRect(0, 0, w, h)
			end

			if selected then
				surface.SetDrawColor(colors.accent)
				surface.DrawRect(0, 0, S(3), h)
			end

			surface.SetDrawColor(colors.border)
			surface.DrawLine(0, h - 1, w, h - 1)
		end

		if item.note then
			local note = MakeLabel(row, item.note, "BeatrunUISmall", theme.text.muted)
			note:Dock(RIGHT)
			note:DockMargin(S(12), 0, 0, 0)
		end

		local name = MakeLabel(row, item.name, "BeatrunUI", item.broken and theme.text.muted or theme.text.primary)
		name:Dock(FILL)
		-- With a medal the label takes the mouse
		name:SetCursor("hand")
		name.DoClick = onClick

		Courses.AddMedal(name, item.medalid, item.authortime)
	end

	function browser:SetItems(items)
		scroll:Clear()
		details:Clear()

		local selected = items[1]

		for _, item in ipairs(items) do
			if item.id == state.selected then selected = item end

			AddRow(item)
		end

		if selected then Select(selected) end
	end

	return browser
end

-- info is { course, name, id, authortime, warning, start = { onClick, enabled }, buttons, rows = { { label, value, onClick, color } } }
function Courses.ShowDetails(panel, info)
	panel:Clear()

	local theme = CurrentTheme()

	Courses.MakeButtonRow(panel, info.buttons)

	local start = MakeButton(panel, "#beatrun.coursesmenu.start", "primary", "BeatrunUI")
	start:SetTall(S(42))
	start:Dock(BOTTOM)
	start:DockMargin(0, S(12), 0, S(8))
	start:SetEnabled(info.start.enabled)
	start.DoClick = info.start.onClick

	local preview = vgui.Create("DPanel", panel)
	preview:SetTall(S(220))
	preview:Dock(TOP)
	preview:DockMargin(0, 0, 0, S(12))
	preview.Paint = function(_, w, h) Courses.DrawCoursePreview(info.course, 0, 0, w, h) end

	local body = MakeScroll(panel)

	local name = MakeLabel(body, info.name, "BeatrunUILarge")
	name:Dock(TOP)
	name:DockMargin(0, 0, 0, S(8))

	Courses.AddMedal(name, info.id, info.authortime)

	if info.warning then Courses.MakeMessage(body, info.warning, theme.buttons.danger.t):DockMargin(0, 0, 0, S(8)) end

	for _, data in ipairs(info.rows) do
		local label, value, onClick, color = unpack(data, 1, 4)

		local row = body:Add("DPanel")
		row:SetTall(draw.GetFontHeight("BeatrunUISmall") + S(8))
		row:Dock(TOP)
		row:DockMargin(0, 0, S(8), 0)
		row.Paint = nil

		MakeLabel(row, "#beatrun.coursesmenu.info." .. label, "BeatrunUISmall", theme.text.muted):Dock(LEFT)

		local text

		if onClick then
			text = Courses.MakeLink(row, value, "BeatrunUISmall", onClick, theme.text.primary)
		else
			text = MakeLabel(row, value, "BeatrunUISmall", color)
		end

		text:Dock(FILL)
		text:DockMargin(S(12), 0, 0, 0)
		text:SetContentAlignment(6)
	end
end

function Courses.FormatTime(time) return string.FormattedTime(time, "%02i:%02i:%03i") end

-- Your best time in the color of its medal
function Courses.AddLocalTime(rows, id, authortime)
	local time = Courses.LocalTime(id)
	if not time then return end

	local medal = BeatrunMedals[Beatrun_GetMedal(time, tonumber(authortime))]

	table.insert(rows, { "yourtime", Courses.FormatTime(time), nil, medal and medal.color })
end

-- options is a list of { text, onClick }
function Courses.OpenMoreMenu(options)
	local menu = DermaMenu()

	for _, option in ipairs(options) do menu:AddOption(L(option[1]), option[2]) end

	UI.StyleMenu(menu, "BeatrunUISmall")

	menu:Open()
end
