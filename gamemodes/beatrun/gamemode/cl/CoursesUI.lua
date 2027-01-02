BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local PaintPanel = UI.PaintPanel
local MakeWindow, MakeButton, MakeLabel = UI.MakeWindow, UI.MakeButton, UI.MakeLabel
local MakeScroll = UI.MakeScroll

local PopupFrame

Beatrun_MapImageCache = Beatrun_MapImageCache or {}

function IsCoursesMenuOpen()
	return IsValid(Courses.Frame) or IsValid(PopupFrame)
end

local previewQueue = {}
local previewRequested = {}
local previewBusy = false
local previewToken = nil
local PREVIEW_TIMEOUT = 10

-- Local courses don't know the Workshop id, their request must not block the one from the database
local function PreviewKey(course) return course.mapName .. (course.workshopId or "") end

local function ProcessPreviewQueue()
	if previewBusy then return end

	if not IsCoursesMenuOpen() then
		for _, course in ipairs(previewQueue) do
			previewRequested[PreviewKey(course)] = nil
		end

		table.Empty(previewQueue)
		return
	end

	local course = table.remove(previewQueue, 1)
	if not course then return end

	previewBusy = true

	local token = {}

	previewToken = token

	local function done()
		if previewToken ~= token then return end

		previewToken = nil
		previewBusy = false

		timer.Simple(0.1, ProcessPreviewQueue)
	end

	timer.Simple(PREVIEW_TIMEOUT, done)

	steamworks.FileInfo(course.workshopId, function(result)
		if previewToken ~= token then return end
		if not result or not result.previewid then return done() end

		steamworks.Download(result.previewid, true, function(name)
			if name then Beatrun_MapImageCache[course.mapName] = AddonMaterial(name) end

			done()
		end)
	end)
end

function Courses.CacheMapPreview(course)
	local mapName = course.mapName
	if not mapName or Beatrun_MapImageCache[mapName] or previewRequested[PreviewKey(course)] then return end

	previewRequested[PreviewKey(course)] = true

	if not course.workshopId then
		if file.Size("maps/thumb/" .. mapName .. ".png", "GAME") > 0 then Beatrun_MapImageCache[mapName] = Material("maps/thumb/" .. mapName .. ".png", "smooth") end

		return
	end

	previewQueue[#previewQueue + 1] = course

	ProcessPreviewQueue()
end

function Courses.CreatePopup(title, w, h)
	if IsValid(PopupFrame) then PopupFrame:Remove() end

	PopupFrame = MakeWindow(title, S(w), S(h))

	return PopupFrame
end

function Courses.MakeButtonRow(frame, buttons)
	local row = vgui.Create("DPanel", frame)
	row:SetTall(S(34))
	row:Dock(BOTTOM)
	row.Paint = nil

	local gap = S(10)

	row.PerformLayout = function(self, w, h)
		local count = #self:GetChildren()
		local bw = (w - gap * (count - 1)) / count

		for i, child in ipairs(self:GetChildren()) do
			child:SetPos((i - 1) * (bw + gap), 0)
			child:SetSize(bw, h)
		end
	end

	for _, data in ipairs(buttons) do
		local btn = MakeButton(row, data.text, data.style)
		btn.DoClick = data.onClick
		if data.enabled == false then btn:SetEnabled(false) end
	end

	return row
end

function Courses.MakePopupMessage(frame, text)
	local label = MakeLabel(frame, text)
	label:Dock(FILL)
	label:SetWrap(true)
	label:SetContentAlignment(5)

	return label
end

function Courses.ClosePopup()
	if IsValid(PopupFrame) then PopupFrame:Close() end
end

function Courses.OpenConfirmPopup(title, message, onConfirm, danger, height)
	local frame = Courses.CreatePopup(title, 520, height or 200)
	Courses.MakeButtonRow(frame, {
		{
			text = "#beatrun.misc.ok",
			style = danger and "danger" or "primary",
			onClick = function()
				Courses.ClosePopup()

				if onConfirm then onConfirm() end
			end
		},
		{
			text = "#beatrun.misc.cancel",
			style = "secondary",
			onClick = Courses.ClosePopup
		}
	})

	Courses.MakePopupMessage(frame, message)
end

function Courses.MakeToolbar(parent)
	local bar = vgui.Create("DPanel", parent)
	bar:SetTall(S(54))
	bar:Dock(TOP)
	bar:DockPadding(S(20), S(10), S(20), S(10))
	bar.Paint = function(self, w, h)
		local theme = CurrentTheme()
		surface.SetDrawColor(theme.header)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(theme.border)
		surface.DrawLine(0, h - 1, w, h - 1)
	end

	return bar
end

function Courses.MakeBody(parent)
	local body = vgui.Create("DPanel", parent)
	body:Dock(FILL)
	body:DockPadding(S(20), S(16), S(20), S(20))
	body.Paint = nil

	return body
end

function Courses.MakeRow(parent, height)
	local row = parent:Add("DPanel")
	row:SetTall(S(height))
	row:Dock(TOP)
	row:DockMargin(0, 0, S(10), S(8))
	row:DockPadding(S(14), S(10), S(12), S(10))
	row.Paint = function(self, w, h)
		local theme = CurrentTheme()
		PaintPanel(w, h, (self:IsHovered() or self:IsChildHovered()) and theme.panels.secondary or theme.panels.primary)
	end

	return row
end

-- From pixelarticons, (c) 2019 Gerrit Halfmann, MIT license
local medalicon = Material("vgui/medal.png")

-- The id can come from the site, and it's used as a file name
function Courses.LocalTime(id)
	if isstring(id) and string.match(id, "^%d+$") then return Beatrun_LocalTime(id) end
end

function Courses.AddMedal(name, id, authortime)
	local medal = BeatrunMedals[Beatrun_GetMedal(Courses.LocalTime(id), tonumber(authortime))]
	if not medal then return end

	local icon = vgui.Create("DPanel", name)
	icon:SetTooltip(L("beatrun.finish.medal"):format(L("beatrun.medal." .. medal.id)))
	icon.Paint = function(self, w, h)
		surface.SetDrawColor(medal.color)
		surface.SetMaterial(medalicon)
		surface.DrawTexturedRect(0, 0, w, h)
	end

	-- Labels ignore the mouse, the tooltip needs it
	name:SetMouseInputEnabled(true)

	name.PerformLayout = function(self, w, h)
		local size = h > 24 and h - h % 24 or h

		icon:SetSize(size, size)
		icon:SetPos(math.min(self:GetTextSize() + S(10), w - size), math.floor((h - size) / 2))
	end
end

function Courses.MakeRowButton(row, text, style, onClick)
	local btn = MakeButton(row, text, style)
	btn:SetWide(math.max(btn:GetWide(), S(110)))
	btn:Dock(RIGHT)
	btn:DockMargin(S(8), 0, 0, 0)
	btn.DoClick = onClick

	return btn
end

function Courses.MakeLink(parent, text, font, onClick, color)
	local link = vgui.Create("DButton", parent)
	link:SetText(text)
	link:SetFont(font or "BeatrunUI")
	link:SetContentAlignment(4)
	link:SetCursor(onClick and "hand" or "arrow")
	link:SizeToContents()
	link.Paint = function(self)
		local theme = CurrentTheme()
		self:SetTextColor(onClick and self:IsHovered() and theme.accent or color or theme.text.muted)
	end

	link.DoClick = function(self) if onClick then onClick(self) end end

	return link
end

function Courses.MakeMessage(parent, text, color)
	local label = MakeLabel(parent, text, "BeatrunUISmall", color or CurrentTheme().text.muted)
	label:Dock(TOP)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)

	return label
end

function Courses.DrawCoursePreview(course, x, y, w, h)
	local theme = CurrentTheme()

	Courses.CacheMapPreview(course)

	local mapMaterial = Beatrun_MapImageCache[course.mapName]
	if mapMaterial and not mapMaterial:IsError() then
		surface.SetMaterial(mapMaterial)
		surface.SetDrawColor(255, 255, 255)

		-- Cropped, the pictures have different sizes
		local mw, mh = mapMaterial:Width(), mapMaterial:Height()
		local scale = math.max(w / mw, h / mh)
		local u, v = (1 - w / (mw * scale)) / 2, (1 - h / (mh * scale)) / 2

		surface.DrawTexturedRectUV(x, y, w, h, u, v, 1 - u, 1 - v)
	else
		surface.SetDrawColor(theme.panels.secondary)
		surface.DrawRect(x, y, w, h)
		draw.SimpleText(course.mapName or "?", "BeatrunUISmall", x + w / 2, y + h / 2, theme.text.dark, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end

	surface.SetDrawColor(theme.border)
	surface.DrawOutlinedRect(x, y, w, h, 1)
end

function Courses.CopyCode(link, code)
	SetClipboardText(code)
	link:SetText("#beatrun.coursesmenu.copied")

	timer.Simple(2, function() if IsValid(link) then link:SetText(code) end end)
end

function Courses.AskAddons(ids, onStart)
	local missing = Beatrun_MissingAddons(ids)
	if #missing == 0 then return onStart() end

	local frame = Courses.CreatePopup("#beatrun.coursesmenu.addons.title", 620, 460)

	Courses.MakeButtonRow(frame, {
		{
			text = "#beatrun.coursesmenu.addons.start",
			style = "danger",
			onClick = function()
				Courses.ClosePopup()
				onStart()
			end
		},
		{ text = "#beatrun.misc.cancel", style = "secondary", onClick = Courses.ClosePopup }
	})

	local info = MakeLabel(frame, "#beatrun.coursesmenu.addons.info", "BeatrunUISmall", CurrentTheme().text.muted)
	info:Dock(TOP)
	info:DockMargin(0, 0, 0, S(10))
	info:SetWrap(true)
	info:SetAutoStretchVertical(true)

	local scroll = MakeScroll(frame)
	scroll:DockMargin(0, 0, 0, S(12))

	for _, id in ipairs(missing) do
		local row = Courses.MakeRow(scroll, 52)
		Courses.MakeRowButton(row, "#beatrun.coursesmenu.addons.open", "secondary", function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. id) end)

		local name = MakeLabel(row, id)
		name:Dock(FILL)

		steamworks.FileInfo(id, function(result)
			if IsValid(name) and result and result.title then name:SetText(result.title) end
		end)
	end
end
