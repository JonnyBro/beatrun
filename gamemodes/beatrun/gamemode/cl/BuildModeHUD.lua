local UI = BeatrunUI
local L = UI.L

-- On big screens the editor grows slower than the menus and leaves more space for the scene
local function EditorScale()
	local scale = ScrH() / 1080

	return scale > 1 and 1 + (scale - 1) * 0.35 or scale
end

local function S(px)
	return math.max(1, math.Round(px * EditorScale()))
end

local function CreateEditorFont()
	surface.CreateFont("BeatrunEditor", {
		font = "x14y24pxHeadUpDaisy",
		extended = true,
		antialias = false,
		shadow = true,
		scanlines = 2,
		weight = 500,
		size = S(18)
	})
end

CreateEditorFont()

local iconcache = {}
local iconqueue = {}

local dummy = ClientsideModel("models/hunter/blocks/cube025x025x025.mdl")
dummy:SetNoDraw(true)

local function IconSize()
	local need = S(60)

	return need <= 64 and 64 or need <= 128 and 128 or 256
end

local function RenderModelIcon(model, size)
	local tex = GetRenderTarget("BMRT" .. size .. "-" .. model, size, size)

	render.PushRenderTarget(tex, 0, 0, size, size)
	render.SuppressEngineLighting(true)

	dummy:SetModel(model)

	local sicon = PositionSpawnIcon(dummy, vector_origin)

	cam.Start3D(sicon.origin, sicon.angles, sicon.fov, 0, 0, size, size)
		render.Clear(0, 0, 0, 0, true, true)
		render.SetWriteDepthToDestAlpha(false)
		render.SetModelLighting(0, 4, 4, 4)
		render.SetModelLighting(1, 2, 2, 2)
		render.SetModelLighting(2, 2, 2, 2)
		render.SetModelLighting(3, 4, 4, 4)
		render.SetModelLighting(4, 3, 3, 3)
		render.SetModelLighting(5, 4, 4, 4)

		dummy:DrawModel()
	cam.End3D()

	render.SuppressEngineLighting(false)
	render.PopRenderTarget()

	return CreateMaterial("BM" .. size .. "-" .. model, "UnlitGeneric", {
		["$vertexcolor"] = 1,
		["$translucent"] = 1,
		["$vertexalpha"] = 1,
		["$basetexture"] = tex:GetName()
	})
end

-- Spawnicons are 64px, anything bigger gets rendered from the model so it isn't blurry
function BuildModeModelIcon(model)
	local size = IconSize()
	local key = size .. model

	if iconcache[key] then return iconcache[key] end

	if size == 64 then
		local spawnicon = "spawnicons/" .. model:Left(-5) .. ".png"

		if file.Exists("materials/" .. spawnicon, "GAME") then
			iconcache[key] = Material(spawnicon, "smooth mips")

			return iconcache[key]
		end
	end

	iconqueue[key] = { model = model, size = size }
end

-- Render targets can't be drawn into from inside clipped vgui paint
hook.Add("HUDPaint", "BuildModeIcons", function()
	local budget = 4

	for key, job in pairs(iconqueue) do
		iconcache[key] = RenderModelIcon(job.model, job.size)
		iconqueue[key] = nil

		budget = budget - 1
		if budget <= 0 then break end
	end
end)

local function ItemIcon(item)
	if item.icon then return item.icon end
	if item.model then return BuildModeModelIcon(item.model) end
end

local CATEGORIES = {
	{ key = "blocks", label = "#beatrun.buildmode.cat.blocks" },
	{ key = "triangles", label = "#beatrun.buildmode.cat.triangles" },
	{ key = "glass", label = "#beatrun.buildmode.cat.glass" },
	{ key = "misc", label = "#beatrun.buildmode.cat.misc" },
	{ key = "entities", label = "#beatrun.buildmode.cat.entities" },
	{ key = "vehicles", label = "#beatrun.buildmode.cat.vehicles" },
	{ key = "npcs", label = "#beatrun.buildmode.cat.npcs" },
	{ key = "custom", label = "#beatrun.buildmode.cat.custom" }
}

local ICON_SIZE = 24
local ENTITY_ICONS = {}

for class, name in pairs({
	br_swingbar = "swingbar",
	br_swingpipe = "swingpipe",
	br_zipline = "zipline",
	br_ladder = "ladder",
	br_balance = "balance",
	br_laser = "laser",
	br_swingrope = "swingrope",
	br_mat = "mat",
	br_hookpoint = "hookpoint",
	br_jumppad = "jumppad",
	br_spawn = "spawn",
	tt_cp = "checkpoint"
}) do ENTITY_ICONS[class] = Material("vgui/editor/" .. name .. ".png") end

local ENTITY_NAMES = {
	br_zipline = "#beatrun.buildmode.zipline",
	br_spawn = "#beatrun.buildmode.spawn"
}

local catalogue = {}

local function PropCategory(model)
	if string.StartWith(model, "models/hunter/blocks/") then return "blocks" end
	if string.StartWith(model, "models/hunter/triangles/") then return "triangles" end
	if string.StartWith(model, "models/props_phx/construct/glass/") then return "glass" end

	return "misc"
end

local function BuildCatalogue()
	table.Empty(catalogue)

	for index, model in ipairs(buildmode_props) do
		table.insert(catalogue, {
			id = index,
			category = PropCategory(model),
			name = string.StripExtension(string.GetFileFromFilename(model)),
			model = model
		})
	end

	local function AddSpawnables(listName, kind, category)
		local items = {}

		for name, data in pairs(list.GetForEdit(listName)) do
			if data.OnCeiling and not data.OnFloor then continue end

			local id = kind .. ":" .. name
			local icon = "entities/" .. name .. ".png"

			table.insert(items, {
				id = id,
				category = category,
				name = L(data.Name or name),
				icon = file.Exists("materials/" .. icon, "GAME") and Material(icon, "smooth mips") or nil,
				model = BuildModeItemModel(id)
			})
		end

		table.sort(items, function(a, b) return a.name < b.name end)
		table.Add(catalogue, items)
	end

	AddSpawnables("Vehicles", "vehicle", "vehicles")
	AddSpawnables("NPC", "npc", "npcs")

	for class in SortedPairs(buildmode_ents) do
		local name = ENTITY_NAMES[class] or scripted_ents.GetMember(class, "PrintName") or class

		table.insert(catalogue, {
			id = class,
			category = "entities",
			name = L(name),
			icon = ENTITY_ICONS[class],
			model = BuildModeItemModel(class)
		})
	end
end

local CUSTOM_FILE = "beatrun/buildmode_models.txt"
local CUSTOM_LIMIT = 60

local customModels = util.JSONToTable(file.Read(CUSTOM_FILE, "DATA") or "") or {}
local customItems = {}

local function SaveCustomModels()
	file.CreateDir("beatrun")
	file.Write(CUSTOM_FILE, util.TableToJSON(customModels))
end

local function IsCatalogueModel(model)
	for _, v in ipairs(buildmode_props) do
		if v == model then return true end
	end

	return false
end

local function AddCustomModel(model)
	model = string.lower(model)

	if IsCatalogueModel(model) then return end

	table.RemoveByValue(customModels, model)
	table.insert(customModels, 1, model)

	while #customModels > CUSTOM_LIMIT do table.remove(customModels) end

	SaveCustomModels()
end

local function CustomItem(model)
	if customItems[model] then return customItems[model] end

	customItems[model] = {
		id = model,
		category = "custom",
		name = string.StripExtension(string.GetFileFromFilename(model)),
		model = model
	}

	return customItems[model]
end

local function CustomList()
	local list, seen = {}, {}

	for _, model in ipairs(customModels) do
		if not seen[model] and util.IsValidModel(model) then
			seen[model] = true
			table.insert(list, CustomItem(model))
		end
	end

	for _, ent in ipairs(buildmode_placed or {}) do
		if IsValid(ent) and ent:GetClass() == "prop_physics" then
			local model = string.lower(ent:GetModel() or "")

			if model ~= "" and not seen[model] and not IsCatalogueModel(model) then
				seen[model] = true
				table.insert(list, CustomItem(model))
			end
		end
	end

	return list
end

local function ItemById(id)
	if BuildModeIsCustomModel(id) then return CustomItem(id) end

	for _, item in ipairs(catalogue) do
		if item.id == id then return item end
	end
end

local function SelectItem(id)
	BuildModeIndex = id or 0

	surface.PlaySound("buttonclick.ogg")

	if BuildModeIndex == 0 then
		SafeRemoveEntity(GhostModel)

		return
	end

	if BuildModeIsCustomModel(BuildModeIndex) then AddCustomModel(BuildModeIndex) end

	BuildModeUpdateGhost()

	PlaceStartPos = nil
	PlaceEndPos = nil
	PlaceAxisLock = 0
end

local panels = {}
local layout = { left = true, bottom = true, right = true, hidden = false }
local docks = {}
local paletteState = { category = "blocks", query = "" }
local helpPanel

local function Root(className)
	local panel = vgui.Create(className or "DPanel")
	panel:SetMouseInputEnabled(true)
	panel:SetKeyboardInputEnabled(false)

	table.insert(panels, panel)

	return panel
end

local function PaintDock(panel, w, h)
	local theme = CurrentTheme()

	if theme.blur then UI.DrawPanelBlur(panel) end

	surface.SetDrawColor(theme.bg)
	surface.DrawRect(0, 0, w, h)

	surface.SetDrawColor(theme.border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)
end

local function DockTitle(parent, text)
	local label = UI.MakeLabel(parent, L(text), "BeatrunEditor", CurrentTheme().text.muted)
	label:Dock(TOP)
	label:DockMargin(0, 0, 0, S(6))

	return label
end

local function AngleText()
	local p, y, r = BuildModeAngle:Unpack()

	return string.format("%d %d %d", math.Round(p), math.Round(y), math.Round(r))
end

local function StatusText()
	local state = BuildModeGetState()

	if state.dragging then
		local text = L("beatrun.buildmode.tool.moving"):format(state.selected)
		if state.axis then text = text .. " | " .. L("beatrun.buildmode.tool.axis"):format(string.upper(state.axis)) end

		return text
	end

	if BuildModeIndex == 0 then return L("beatrun.buildmode.selected"):format(state.selected) end

	local item = ItemById(BuildModeIndex)
	local parts = {
		L("beatrun.buildmode.tool.placing"):format(item and item.name or tostring(BuildModeIndex)),
		L("beatrun.buildmode.property.angle") .. ": " .. AngleText(),
		L("beatrun.buildmode.hint.distance") .. ": " .. math.Round(state.distance)
	}

	if BuildModeIndex == "tt_cp" and BuildModePlaceRing then table.insert(parts, 2, L("beatrun.buildmode.tool.ring")) end
	if state.secondPoint then table.insert(parts, 2, L("beatrun.buildmode.tool.secondpoint")) end
	if BuildModeSpawnable(BuildModeIndex) == "npc" then table.insert(parts, 2, L(BuildModePlaceAI and "beatrun.buildmode.tool.aion" or "beatrun.buildmode.tool.aioff")) end

	return table.concat(parts, " | ")
end

-- Panels with a tip function show its text here while they are hovered
local function BuildTooltip()
	local panel = Root()
	panel:SetMouseInputEnabled(false)
	panel:SetZPos(100)

	local text

	panel.Think = function(self)
		local hovered = vgui.GetHoveredPanel()
		text = IsValid(hovered) and hovered.tip and hovered.tip() or nil

		if not text then return end

		surface.SetFont("BeatrunEditor")

		local w, h = surface.GetTextSize(text)
		w, h = w + S(16), h + S(8)

		local x, y = hovered:LocalToScreen(0, 0)
		local below = y + hovered:GetTall() + S(6)

		self:SetSize(w, h)
		self:SetPos(math.Clamp(x + (hovered:GetWide() - w) / 2, S(4), ScrW() - w - S(4)), below + h < ScrH() / 2 and below or y - h - S(6))
	end

	panel.Paint = function(self, w, h)
		if not text then return end

		local theme = CurrentTheme()

		surface.SetDrawColor(20, 20, 20, 245)
		surface.DrawRect(0, 0, w, h)

		surface.SetDrawColor(theme.accent)
		surface.DrawOutlinedRect(0, 0, w, h, 1)

		draw.SimpleText(text, "BeatrunEditor", w / 2, h / 2, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
end

local function OpenFieldEditor(field, placeholder, text, onChange, onEnter)
	if IsValid(field.editor) then return end

	local x, y = field:LocalToScreen(0, 0)

	local editor = vgui.Create("EditablePanel")
	editor:SetPos(x, y)
	editor:SetSize(field:GetWide(), field:GetTall())
	editor:MakePopup()

	table.insert(panels, editor)
	field.editor = editor

	local entry = UI.MakeTextEntry(editor, placeholder)
	entry:Dock(FILL)
	entry:SetFont("BeatrunEditor")
	entry:SetText(text or "")
	entry:SetUpdateOnType(true)
	entry:RequestFocus()
	entry:SetCaretPos(#(text or ""))

	local function Close()
		if IsValid(editor) then editor:Remove() end
	end

	function entry:OnValueChange(value)
		if onChange then onChange(value or "") end
	end

	entry.OnEnter = function(self)
		local value = self:GetValue()

		Close()

		if onEnter then onEnter(value) end
	end

	editor.mouseWasDown = true

	editor.Think = function(self)
		if input.IsKeyDown(KEY_ESCAPE) then return Close() end

		local down = input.IsMouseDown(MOUSE_LEFT) or input.IsMouseDown(MOUSE_RIGHT)

		if down and not self.mouseWasDown and not (self:IsHovered() or self:IsChildHovered()) then Close() end

		self.mouseWasDown = down
	end
end

local function PaintField(field, w, h, text, placeholder, stripe)
	local theme = CurrentTheme()

	surface.SetDrawColor(theme.panels.primary)
	surface.DrawRect(0, 0, w, h)

	surface.SetDrawColor(field:IsHovered() and theme.text.muted or theme.border)
	surface.DrawOutlinedRect(0, 0, w, h, 1)

	if stripe then
		surface.SetDrawColor(stripe)
		surface.DrawRect(0, 0, S(3), h)
	end

	if IsValid(field.editor) then return end

	local empty = text == ""

	draw.SimpleText(empty and L(placeholder) or text, "BeatrunEditor", S(7), h / 2, empty and theme.text.muted or theme.text.primary, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end

local function SetProperty(list, name, value)
	local ents = {}

	for _, ent in ipairs(list) do
		if IsValid(ent) then table.insert(ents, ent) end
	end

	if #ents == 0 then return end

	net.Start("BuildMode_Property")
		net.WriteUInt(#ents, 16)

		for _, ent in ipairs(ents) do net.WriteEntity(ent) end

		net.WriteString(name)
		net.WriteFloat(value)
	net.SendToServer()

	if name == "cpnum" then timer.Simple(0.1, LoadCheckpoints) end
end

-- Follows the gizmo while something is dragged
local function ShownPos(ent) return ent:GetRenderOrigin() or ent:GetPos() end
local function ShownAng(ent) return ent:GetRenderAngles() or ent:GetAngles() end

local AXIS_X, AXIS_Y, AXIS_Z = Color(230, 60, 60), Color(80, 200, 80), Color(70, 120, 255)

local function PropertyRows(ent)
	local class = ent:GetClass()
	local rows = {}

	local function Number(label, fields) table.insert(rows, { label = label, fields = fields }) end
	local function Toggle(label, get, click) table.insert(rows, { label = label, get = get, click = click }) end

	Number(ent.GetStartPos and "start" or "position", {
		{ "x", AXIS_X, function() return ShownPos(ent).x end },
		{ "y", AXIS_Y, function() return ShownPos(ent).y end },
		{ "z", AXIS_Z, function() return ShownPos(ent).z end }
	})

	local yaw = { "yaw", AXIS_Z, function() return ShownAng(ent).y end }

	if ent.GetStartPos then
		Number("end", {
			{ "endx", AXIS_X, function() return ent:GetEndPos().x end },
			{ "endy", AXIS_Y, function() return ent:GetEndPos().y end },
			{ "endz", AXIS_Z, function() return ent:GetEndPos().z end }
		})
	elseif class == "br_ladder" or class == "br_balance" or class == "br_spawn" or ent:IsNPC() then
		Number("angle", { yaw })
	else
		Number("angle", {
			{ "pitch", AXIS_Y, function() return ShownAng(ent).p end },
			yaw,
			{ "roll", AXIS_X, function() return ShownAng(ent).r end }
		})
	end

	if class == "br_ladder" then
		Number("length", { { "length", nil, function() return ent:GetLadderHeight() + 75 end } })
	elseif class == "br_balance" then
		Number("length", { { "length", nil, function() return ent:GetBalanceLength() end } })
	elseif class == "br_jumppad" then
		Number("power", { { "power", nil, function() return ent:GetPower() end } })
	elseif class == "tt_cp" then
		Number("number", { { "cpnum", nil, function() return ent:GetCPNum() end } })
		Toggle("tall", function() return ent:GetTall() end, function() SetProperty({ ent }, "tall", ent:GetTall() and 0 or 1) end)
		Toggle("ring", function() return ent:GetRing() end, function() SetProperty({ ent }, "ring", ent:GetRing() and 0 or 1) end)
	elseif class == "br_zipline" then
		Toggle("twoway", function() return ent:GetTwoWay() end, function() SetProperty({ ent }, "twoway", ent:GetTwoWay() and 0 or 1) end)
	elseif class == "prop_physics" and not buildmode_propmatsblacklist[buildmode_props_index[ent:GetModel()]] then
		Toggle("highlight", function() return ent:GetMaterial() == "medge/redplainplastervertex" end, buildmodeinputs.highlight)
	elseif ent:IsNPC() then
		Toggle("ai", function() return not ent:GetNW2Bool("BRNoAI") end, buildmodeinputs.ai)
	end

	return rows
end

local function PropertyTitle(ent)
	local class = ent:GetClass()
	local model = string.lower(ent:GetModel() or "")
	local id = BuildModeEntitySpawnable(ent) or class == "prop_physics" and (buildmode_props_index[model] or model) or class
	local item = ItemById(id)

	return item and item.name or class
end

local function FormatNumber(value, digits)
	local text = string.format("%." .. (digits or 2) .. "f", value)

	-- Without zeros at the end and "-0"
	if string.find(text, ".", 1, true) then text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "") end

	return text == "-0" and "0" or text
end

-- Numbers with + - * / ^ and brackets, returns nothing if there is a mistake
local function Calculate(text)
	text = string.gsub(string.gsub(text, "%s", ""), ",", ".")

	local pos = 1
	local Sum

	local function Take(pattern)
		local found = string.match(text, "^" .. pattern, pos)
		if found then pos = pos + #found end

		return found
	end

	local function Factor()
		if Take("%+") then return Factor() end

		if Take("%-") then
			local value = Factor()

			return value and -value
		end

		local value

		if Take("%(") then
			value = Sum()

			if not Take("%)") then return end
		else
			value = tonumber(Take("%d*%.?%d*"))
		end

		if value and Take("%^") then
			local power = Factor()

			return power and value ^ power
		end

		return value
	end

	local function Product()
		local value = Factor()

		while value do
			local sign = Take("[*/]")
			if not sign then break end

			local other = Factor()
			if not other then return end

			value = sign == "*" and value * other or value / other
		end

		return value
	end

	Sum = function()
		local value = Product()

		while value do
			local sign = Take("[+-]")
			if not sign then break end

			local other = Product()
			if not other then return end

			value = sign == "+" and value + other or value - other
		end

		return value
	end

	local result = Sum()

	-- Division by zero gives infinity or NaN
	if result and pos > #text and math.abs(result) < math.huge then return result end
end

local SHARED_ROWS = { position = true, angle = true, highlight = true, ai = true }

-- Rows of all entities together: every field and toggle gets a list of targets
local function InspectorRows(ents)
	local rows, bylabel = {}, {}

	for _, ent in ipairs(ents) do
		for _, data in ipairs(PropertyRows(ent)) do
			if #ents > 1 and not SHARED_ROWS[data.label] then continue end

			local row = bylabel[data.label]

			if not row then
				row = { label = data.label, click = data.click, targets = {}, fields = data.fields and {}, byname = {} }
				bylabel[data.label] = row

				table.insert(rows, row)
			end

			if data.get then table.insert(row.targets, { ent = ent, get = data.get }) end

			for _, field in ipairs(data.fields or {}) do
				local name, stripe, get = field[1], field[2], field[3]

				if not row.byname[name] then
					row.byname[name] = { name = name, stripe = stripe, targets = {} }

					table.insert(row.fields, row.byname[name])
				end

				table.insert(row.byname[name].targets, { ent = ent, get = get })
			end
		end
	end

	return rows
end

-- Returns nothing if the entities have different values
local function CommonValue(targets)
	local value

	for _, target in ipairs(targets) do
		if IsValid(target.ent) then
			local new = target.get()

			if value == nil then
				value = new
			elseif isnumber(new) and math.abs(new - value) > 0.005 or not isnumber(new) and new ~= value then
				return
			end
		end
	end

	return value
end

local ANGLE_FIELDS = { pitch = "p", yaw = "y", roll = "r" }

local function ScrubValue(name, value, pixels)
	if name == "cpnum" then return math.max(1, value + math.Round(pixels / 20)) end
	if ANGLE_FIELDS[name] then return BuildModeSnapAngle(value + pixels) end

	return BuildModeSnapToGrid(value + pixels * (input.IsKeyDown(KEY_LCONTROL) and 0.1 or 1))
end

local function PreviewProperty(ent, name, value)
	if not IsValid(ent) then return end

	local pos, ang = ent:GetPos(), ent:GetAngles()
	local endpos = ent.GetStartPos and ent:GetEndPos()

	if ANGLE_FIELDS[name] then
		ang[ANGLE_FIELDS[name]] = value
	elseif name == "x" or name == "y" or name == "z" then
		pos[name] = value
	elseif endpos and string.StartsWith(name, "end") then
		endpos[string.sub(name, 4)] = value
	else
		return
	end

	BuildModePreview(ent, pos, ang, endpos)
end

local function BuildInspector()
	local panel = Root()
	panel:SetWide(S(320))

	local pad = S(12)
	local rowH = S(28)
	local gap = S(6)
	local lineH = draw.GetFontHeight("BeatrunEditor")
	local shown, count = {}, 0
	local title = ""

	panel.Paint = function(self, w, h)
		local theme = CurrentTheme()

		PaintDock(self, w, h)

		draw.SimpleText(L("beatrun.buildmode.properties"), "BeatrunEditor", pad, pad, theme.text.muted)
		draw.SimpleText(title, "BeatrunEditor", pad, pad + lineH + gap, count > 0 and theme.text.primary or theme.text.muted)
	end

	local function AddField(row, x, w, data)
		local name, targets = data.name, data.targets
		local list = {}

		for i, target in ipairs(targets) do list[i] = target.ent end

		local field = vgui.Create("DButton", row)
		field:SetText("")
		field:SetCursor("sizewe")
		field:SetPos(x, row:GetTall() - rowH)
		field:SetSize(w, rowH)

		field.Paint = function(self, fw, fh)
			local value = self.scrubbed or CommonValue(targets)
			local text = "-"

			if value then
				surface.SetFont("BeatrunEditor")

				for digits = 2, 0, -1 do
					text = FormatNumber(value, digits)
					if surface.GetTextSize(text) <= fw - S(8) then break end
				end
			end

			PaintField(self, fw, fh, text, "", data.stripe)
		end

		local function OpenEditor()
			local value = CommonValue(targets)

			OpenFieldEditor(field, "", value and FormatNumber(value) or "", nil, function(text)
				local number = Calculate(text)

				if number then SetProperty(list, name, number) end
			end)
		end

		-- A click opens the text field, dragging changes the number
		field.OnMousePressed = function(self, code)
			if code ~= MOUSE_LEFT then return end

			self.pressx = gui.MouseX()
			self.pressvalue = CommonValue(targets)
			self:MouseCapture(true)
		end

		field.Think = function(self)
			if not self.pressx or not self.pressvalue then return end

			local pixels = gui.MouseX() - self.pressx
			if not self.scrubbed and math.abs(pixels) < 4 then return end

			self.scrubbed = ScrubValue(name, self.pressvalue, pixels)

			for _, ent in ipairs(list) do PreviewProperty(ent, name, self.scrubbed) end
		end

		field.OnMouseReleased = function(self)
			if not self.pressx then return end

			local value = self.scrubbed

			self.pressx, self.scrubbed = nil, nil
			self:MouseCapture(false)

			if not value then return OpenEditor() end

			SetProperty(list, name, value)

			local previews = {}
			for _, ent in ipairs(list) do previews[ent] = true end

			BuildModeClearPreview(previews)
		end
	end

	local function Fill()
		local ents = {}

		panel:Clear()
		shown = {}

		for ent, _ in pairs(buildmode_selected) do
			if IsValid(ent) then
				shown[ent] = true

				table.insert(ents, ent)
			end
		end

		count = #ents
		title = count == 1 and PropertyTitle(ents[1]) or L("beatrun.buildmode.selected"):format(count)

		local width = panel:GetWide() - pad * 2
		local half = math.floor(width / 2)
		local top = pad + (lineH + gap) * 2 + gap

		for _, data in ipairs(InspectorRows(ents)) do
			-- Three numbers don't fit next to the label
			local tall = data.fields and #data.fields > 1

			local row = vgui.Create("DPanel", panel)
			row:SetPos(pad, top)
			row:SetSize(width, tall and lineH + S(4) + rowH or rowH)

			local label = L("beatrun.buildmode.property." .. data.label)

			row.Paint = function(self, w, h)
				draw.SimpleText(label, "BeatrunEditor", 0, tall and 0 or h / 2, CurrentTheme().text.muted, TEXT_ALIGN_LEFT, tall and TEXT_ALIGN_TOP or TEXT_ALIGN_CENTER)
			end

			if tall then
				local fieldW = math.floor((width - gap * (#data.fields - 1)) / #data.fields)

				for i, field in ipairs(data.fields) do AddField(row, (i - 1) * (fieldW + gap), fieldW, field) end
			elseif data.fields then
				AddField(row, half, width - half, data.fields[1])
			else
				local button = vgui.Create("DButton", row)
				button:SetText("")
				button:SetPos(half, 0)
				button:SetSize(width - half, rowH)
				button.DoClick = data.click

				button.Paint = function(self, w, h)
					local value = CommonValue(data.targets)

					PaintField(self, w, h, value == nil and "-" or L(value and "beatrun.buildmode.on" or "beatrun.buildmode.off"), "")
				end
			end

			top = top + row:GetTall() + S(10)
		end
	end

	panel.Think = function()
		local now = 0

		for ent, _ in pairs(buildmode_selected) do
			if IsValid(ent) then
				now = now + 1

				if not shown[ent] then return Fill() end
			end
		end

		if now ~= count then Fill() end
	end

	Fill()

	return panel
end

local CURSOR = {
	{ 0, 0 }, { 0.55, 0.53 }, { 0.32, 0.53 }, { 0.45, 0.83 },
	{ 0.33, 0.88 }, { 0.2, 0.58 }, { 0, 0.75 }
}

local cursorPoly = {}

local function DrawCursorIcon(w, h, color)
	local size = math.min(w, h) * 0.5
	local x, y = w / 2 - size * 0.28, h / 2 - size * 0.45

	for i, p in ipairs(CURSOR) do
		cursorPoly[i] = cursorPoly[i] or {}
		cursorPoly[i].x = x + p[1] * size
		cursorPoly[i].y = y + p[2] * size
	end

	draw.NoTexture()
	surface.SetDrawColor(color)
	surface.DrawPoly(cursorPoly)
end

local paletteDrag = false

local function BuildPalette()
	local panel = Root()
	panel:SetSize(ScrW(), S(196))
	panel:DockPadding(S(12), S(6), S(6), S(8))

	panel.Paint = function(self, w, h) PaintDock(self, w, h) end

	local header = vgui.Create("DPanel", panel)
	header:SetTall(S(30))
	header:Dock(TOP)
	header:DockMargin(0, 0, S(6), S(8))
	header.Paint = nil

	-- Search, or a model path in the custom category
	local search = vgui.Create("DButton", header)
	search:SetWide(S(380))
	search:Dock(RIGHT)
	search:SetText("")
	search:SetCursor("beam")

	local function IsPathField() return paletteState.category == "custom" and paletteState.query == "" end

	search.Paint = function(self, w, h)
		PaintField(self, w, h, paletteState.query, IsPathField() and "#beatrun.buildmode.custom.path" or "#beatrun.buildmode.search")
	end

	local infoText = UI.MakeLabel(panel, "#beatrun.buildmode.custom.info", "AEUIDefault", CurrentTheme().text.muted)
	infoText:Dock(TOP)
	infoText:DockMargin(0, 0, S(6), S(6))
	infoText:SetWrap(true)
	infoText:SetAutoStretchVertical(true)

	local scroll = UI.MakeScroll(panel)

	local grid = scroll:Add("DIconLayout")
	grid:Dock(TOP)
	grid:SetSpaceX(S(6))
	grid:SetSpaceY(S(6))

	local cell = S(66)

	local function AddCell(item)
		local btn = grid:Add("DButton")
		btn:SetSize(cell, cell)
		btn:SetText("")
		btn:SetCursor("hand")

		btn.Paint = function(self, w, h)
			local theme = CurrentTheme()
			local id = item and item.id or 0
			local selected = BuildModeIndex == id

			surface.SetDrawColor(selected and ColorAlpha(theme.accent, 40) or theme.panels.primary)
			surface.DrawRect(0, 0, w, h)

			if item then
				local icon = ItemIcon(item)

				if icon and icon == ENTITY_ICONS[item.id] then
					local iconsize = w - S(6)
					iconsize = iconsize - iconsize % ICON_SIZE

					local offset = math.floor((w - iconsize) / 2)

					surface.SetDrawColor(theme.text.primary)
					surface.SetMaterial(icon)
					surface.DrawTexturedRect(offset, offset, iconsize, iconsize)
				elseif icon then
					surface.SetDrawColor(255, 255, 255)
					surface.SetMaterial(icon)
					surface.DrawTexturedRect(S(3), S(3), w - S(6), h - S(6))
				end
			else
				DrawCursorIcon(w, h, theme.text.primary)
			end

			if selected then
				surface.SetDrawColor(theme.accent)
				surface.DrawOutlinedRect(0, 0, w, h, S(2))
			elseif self:IsHovered() then
				surface.SetDrawColor(theme.text.primary)
				surface.DrawOutlinedRect(0, 0, w, h, 1)
			else
				surface.SetDrawColor(theme.border)
				surface.DrawOutlinedRect(0, 0, w, h, 1)
			end
		end

		btn.tip = function() return item and item.name or L("beatrun.buildmode.tool.select") end

		-- Can be dragged right into the scene, so it doesn't wait for the release
		btn.OnMousePressed = function(self, code)
			if code ~= MOUSE_LEFT then return end

			SelectItem(item and item.id or 0)

			paletteDrag = item ~= nil
		end
	end

	local function Rebuild()
		grid:Clear()

		AddCell(nil)

		local query = string.lower(string.Trim(paletteState.query))
		local custom = paletteState.category == "custom" and query == ""

		infoText:SetVisible(custom)
		panel:InvalidateLayout()

		if custom then
			for _, item in ipairs(CustomList()) do AddCell(item) end
		else
			local items = catalogue

			if query ~= "" then
				items = table.Add(table.Copy(catalogue), CustomList())
			end

			for _, item in ipairs(items) do
				local match

				if query ~= "" then
					match = string.find(string.lower(item.name), query, 1, true) ~= nil or (isstring(item.id) and string.find(item.id, query, 1, true) ~= nil)
				else
					match = item.category == paletteState.category
				end

				if match then AddCell(item) end
			end
		end

		grid:Layout()
	end

	for _, cat in ipairs(CATEGORIES) do
		local tab = vgui.Create("DButton", header)
		tab:SetText(L(cat.label))
		tab:SetFont("BeatrunEditor")
		tab:SizeToContentsX(S(24))
		tab:Dock(LEFT)

		tab.Paint = function(self, w, h)
			local theme = CurrentTheme()
			local active = paletteState.category == cat.key

			self:SetTextColor(active and theme.text.primary or self:IsHovered() and theme.accent or theme.text.muted)

			if active then
				surface.SetDrawColor(theme.accent)
				surface.DrawRect(0, h - S(3), w, S(3))
			end
		end

		tab.DoClick = function()
			paletteState.category = cat.key
			paletteState.query = ""

			Rebuild()
		end
	end

	local function AddModel(value)
		local model = string.lower(string.Trim(string.Replace(value, "\\", "/")))
		if model == "" then return end

		if not BuildModeIsValidModelPath(model) then
			BeatrunUI.Notify(L("beatrun.buildmode.custom.invalid"):format(model), NOTIFY_ERROR, 4)
			surface.PlaySound("buttons/button10.wav")

			return
		end

		SelectItem(model)
		Rebuild()
	end

	search.DoClick = function(self)
		if IsPathField() then return OpenFieldEditor(self, "#beatrun.buildmode.custom.path", "", nil, AddModel) end

		OpenFieldEditor(self, "#beatrun.buildmode.search", paletteState.query, function(value)
			paletteState.query = value

			timer.Create("Beatrun_BuildModeSearch", 0.15, 1, function()
				if IsValid(grid) then Rebuild() end
			end)
		end)
	end

	panel.Think = function()
		if paletteDrag and not input.IsMouseDown(MOUSE_LEFT) then
			paletteDrag = false

			if not UI.IsCursorOverUI() then
				buildmodeinputsmouse[MOUSE_LEFT]()

				-- Ziplines still need the second point
				if not PlaceStartPos then SelectItem(0) end
			end
		end

		local count = #(buildmode_placed or {})
		if count == panel.placedCount then return end

		panel.placedCount = count

		if IsPathField() then Rebuild() end
	end

	Rebuild()

	return panel
end

local ApplyLayout

local function ToggleDock(name)
	layout[name] = not layout[name]

	ApplyLayout()
end

-- Icons are from pixelarticons, (c) 2019 Gerrit Halfmann, MIT license

local function BuildToolbar()
	local panel = Root()
	panel:SetSize(ScrW(), S(40))

	panel.Paint = function(self, w, h) PaintDock(self, w, h) end

	local size = S(32)
	local margin = (panel:GetTall() - size) / 2

	local function HasSelection() return next(buildmode_selected) ~= nil end

	local function Tool(icon, tip, key, onClick, options)
		options = options or {}

		local material = Material("vgui/editor/icons/" .. icon .. ".png")

		-- Pixel icons are sharp only at their own size or a multiple of it
		local iconsize = S(ICON_SIZE)
		if iconsize > ICON_SIZE then iconsize = iconsize - iconsize % ICON_SIZE end

		local btn = vgui.Create("DButton", panel)
		btn:SetText("")
		btn:SetCursor("hand")
		btn:SetSize(options.width or size, size)

		btn.tip = function() return L(tip) .. (key and "  [" .. BuildModeKeyText(key) .. "]" or "") end

		btn.DoClick = function()
			if not options.enabled or options.enabled() then onClick() end
		end

		btn.Paint = function(self, w, h)
			local theme = CurrentTheme()
			local enabled = not options.enabled or options.enabled()
			local color = enabled and theme.text.primary or theme.text.dark

			if options.active and options.active() then
				surface.SetDrawColor(ColorAlpha(theme.accent, 90))
				surface.DrawRect(0, 0, w, h)
			end

			if enabled and self:IsHovered() then
				surface.SetDrawColor(theme.accent)
				surface.DrawOutlinedRect(0, 0, w, h, 1)
			end

			local offset = math.floor((h - iconsize) / 2)

			surface.SetDrawColor(color)
			surface.SetMaterial(material)
			surface.DrawTexturedRect(offset, offset, iconsize, iconsize)

			if options.text then draw.SimpleText(options.text(), "BeatrunEditor", h, h / 2, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
		end

		return btn
	end

	local function TextWidth(text)
		surface.SetFont("BeatrunEditor")

		return size + surface.GetTextSize(text) + S(10)
	end

	local function StepText(value) return value > 0 and tostring(value) or L("beatrun.buildmode.off") end

	-- false is a gap between groups
	local function Place(x, buttons)
		for _, btn in ipairs(buttons) do
			if btn then
				btn:SetPos(x, margin)
				x = x + btn:GetWide() + S(2)
			else
				x = x + S(14)
			end
		end

		return x
	end

	local stepW = math.max(TextWidth("22.5"), TextWidth(L("beatrun.buildmode.off")))

	Place(margin, {
		Tool("move", "#beatrun.buildmode.action.move", "move", buildmodeinputs.move, { active = function() return BuildModeTool == "move" end }),
		Tool("rotate", "#beatrun.buildmode.action.rotate", "rotate", buildmodeinputs.rotate, { active = function() return BuildModeTool == "rotate" end }),
		Tool("axes", "#beatrun.buildmode.hint.localaxes", "axes", buildmodeinputs.axes, { active = function() return BuildModeLocalAxes end }),
		false,
		Tool("grid", "#beatrun.buildmode.action.grid", "grid", buildmodeinputs.grid, { width = stepW, text = function() return StepText(BuildModeGridSize()) end }),
		Tool("angle", "#beatrun.buildmode.action.anglestep", "anglestep", buildmodeinputs.anglestep, { width = stepW, text = function() return StepText(BuildModeAngleStep()) end }),
		Tool("snap", "#beatrun.buildmode.hint.facesnap", "facesnap", buildmodeinputs.facesnap, { active = function() return BuildModeFaceSnap end }),
		false,
		Tool("undo", "#beatrun.buildmode.action.undo", "undo", buildmodeinputs.undo),
		Tool("redo", "#beatrun.buildmode.action.redo", "redo", buildmodeinputs.redo),
		false,
		Tool("copy", "#beatrun.buildmode.action.copy", "copy", buildmodeinputs.copy, { enabled = HasSelection }),
		Tool("highlight", "#beatrun.buildmode.action.highlight", "highlight", buildmodeinputs.highlight, { enabled = HasSelection }),
		Tool("delete", "#beatrun.buildmode.action.delete", "delete", buildmodeinputs.delete, { enabled = HasSelection })
	})

	local play = Tool("play", "#beatrun.buildmode.action.play", "play", function() BuildModePlay() end)
	play:SetPos((panel:GetWide() - size) / 2, margin)

	local right = {
		Tool("left", "#beatrun.buildmode.action.list", "list", function() ToggleDock("left") end, { active = function() return layout.left end }),
		Tool("bottom", "#beatrun.buildmode.palette", nil, function() ToggleDock("bottom") end, { active = function() return layout.bottom end }),
		Tool("right", "#beatrun.buildmode.properties", nil, function() ToggleDock("right") end, { active = function() return layout.right end }),
		false,
		Tool("help", "#beatrun.buildmode.action.help", "help", function() BuildModeToggleHelp() end)
	}

	table.insert(right, Tool("rules", "#beatrun.rules.title", nil, BuildModeOpenRules, { active = function() return next(Course_Rules) ~= nil end }))

	if not game.SinglePlayer() and LocalPlayer():IsSuperAdmin() then
		table.insert(right, Tool("builders", "#beatrun.buildmode.invite.title", nil, BuildModeOpenInvites))
	end

	local save = UI.MakeButton(panel, L("beatrun.buildmode.action.save"), "primary", "BeatrunEditor")
	save:SetTall(size)
	save.DoClick = function() UI.OpenCourseSave() end

	table.Add(right, { false, save, Tool("exit", "#beatrun.buildmode.action.exit", nil, function() RunConsoleCommand("Beatrun_BuildMode") end) })

	Place(panel:GetWide() - Place(0, right) - margin, right)

	return panel
end

local HINTS = {
	flying = {
		{ "{forward} {left} {back} {right}", "#beatrun.buildmode.hint.flymove" },
		{ "{up} {down}", "#beatrun.buildmode.hint.updown" },
		{ "{fast}", "#beatrun.buildmode.hint.fast" },
		{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.flyspeed" },
		{ "#beatrun.buildmode.key.mmb", "#beatrun.buildmode.hint.flymode" },
		{ "{play}", "#beatrun.buildmode.hint.play" }
	},
	moving = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.confirm" },
		{ "#beatrun.buildmode.key.rmb", "#beatrun.buildmode.hint.cancel" },
		{ "{axis}", "#beatrun.buildmode.hint.axis" },
		{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.rotate" },
		{ "{grid}", "#beatrun.buildmode.hint.grid" }
	},
	secondpoint = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.endpoint" },
		{ "SHIFT", "#beatrun.buildmode.hint.twoway" },
		{ "#beatrun.buildmode.key.rmbclick", "#beatrun.buildmode.hint.cancelplace" }
	},
	placing = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.place" },
		{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.rotate" },
		{ "{tiltx} {tiltxback} {tilty} {tiltyback}", "#beatrun.buildmode.hint.tilt" },
		{ "CTRL", "#beatrun.buildmode.hint.fine" },
		{ "{resetangle}", "#beatrun.buildmode.hint.resetangle" },
		{ "{farther} {closer}", "#beatrun.buildmode.hint.distance" },
		{ "{cycle}+{wheel}", "#beatrun.buildmode.hint.cycle" }
	},
	placingcp = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.place" },
		{ "{ring}", "#beatrun.buildmode.hint.ring" },
		{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.rotate" },
		{ "{farther} {closer}", "#beatrun.buildmode.hint.distance" },
		{ "{cycle}+{wheel}", "#beatrun.buildmode.hint.cycle" }
	},
	placingnpc = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.place" },
		{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.rotate" },
		{ "{ai}", "#beatrun.buildmode.hint.placeai" },
		{ "{farther} {closer}", "#beatrun.buildmode.hint.distance" },
		{ "{cycle}+{wheel}", "#beatrun.buildmode.hint.cycle" }
	},
	selected = {
		{ "{move}", "#beatrun.buildmode.hint.move" },
		{ "{rotate}", "#beatrun.buildmode.hint.rotate" },
		{ "{axes}", "#beatrun.buildmode.hint.localaxes" },
		{ "{focus}", "#beatrun.buildmode.hint.focus" },
		{ "{copy}", "#beatrun.buildmode.hint.copy" },
		{ "{floor}", "#beatrun.buildmode.hint.drop" },
		{ "{highlight}", "#beatrun.buildmode.hint.highlight" },
		{ "{delete}", "#beatrun.buildmode.hint.delete" },
		{ "{ai}", "#beatrun.buildmode.hint.toggleai" },
		{ "CTRL+{lmb}", "#beatrun.buildmode.hint.addselect" },
		{ "{undo}", "#beatrun.buildmode.hint.undo" },
		{ "{redo}", "#beatrun.buildmode.hint.redo" }
	},
	idle = {
		{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.select" },
		{ "#beatrun.buildmode.key.drag", "#beatrun.buildmode.hint.dragobject" },
		{ "#beatrun.buildmode.key.rmbhold", "#beatrun.buildmode.hint.look" },
		{ "#beatrun.buildmode.key.mmb", "#beatrun.buildmode.hint.flymode" },
		{ "{play}", "#beatrun.buildmode.hint.play" },
		{ "{checkpoint}", "#beatrun.buildmode.hint.checkpoint" },
		{ "{spawnmenu}", "#beatrun.buildmode.hint.spawnmenu" }
	}
}

local function KeyText(key)
	return (string.gsub(L(key), "{(%w+)}", function(name) return BuildModeKeyText(name) or L("beatrun.buildmode.key." .. name) end))
end

local function HintContext()
	local state = BuildModeGetState()

	if state.camera then return "flying" end
	if state.dragging then return "moving" end
	if BuildModeIndex ~= 0 then
		if state.secondPoint then return "secondpoint" end

		if BuildModeIndex == "tt_cp" then return "placingcp" end

		return BuildModeSpawnable(BuildModeIndex) == "npc" and "placingnpc" or "placing"
	end
	if state.selected > 0 then return "selected" end

	return "idle"
end

local function SaveText()
	local saved, autosaved = BuildModeSaveState()

	if saved == nil then return "" end
	if saved then return L("beatrun.buildmode.save.saved") end

	local text = L("beatrun.buildmode.save.unsaved")
	if not autosaved then return text end

	local minutes = math.floor(autosaved / 60)

	return text .. ", " .. (minutes > 0 and L("beatrun.buildmode.save.autosaved"):format(minutes) or L("beatrun.buildmode.save.autosavednow"))
end

local function BuildStatusBar()
	local panel = Root()
	panel:SetMouseInputEnabled(false)
	panel:SetSize(ScrW(), S(28))

	panel.Paint = function(self, w, h)
		local theme = CurrentTheme()
		local pad, gap = S(12), S(18)

		PaintDock(self, w, h)

		local x = pad + draw.SimpleText(StatusText(), "BeatrunEditor", pad, h / 2, theme.text.primary, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) + gap * 2

		surface.SetFont("BeatrunEditor")

		-- What doesn't fit is in the list of all keys
		local help = KeyText("{help} ") .. L("beatrun.buildmode.hint.help")
		local save = SaveText()
		local saveX = w - pad - surface.GetTextSize(help) - gap
		local limit = saveX - surface.GetTextSize(save) - gap

		draw.SimpleText(save, "BeatrunEditor", saveX, h / 2, theme.text.primary, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		draw.SimpleText(help, "BeatrunEditor", w - pad, h / 2, theme.text.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)

		for _, hint in ipairs(HINTS[HintContext()]) do
			local key, text = KeyText(hint[1]) .. " ", L(hint[2])

			surface.SetFont("BeatrunEditor")

			local keyW, textW = surface.GetTextSize(key), surface.GetTextSize(text)
			if x + keyW + textW > limit then break end

			draw.SimpleText(key, "BeatrunEditor", x, h / 2, theme.text.primary, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			draw.SimpleText(text, "BeatrunEditor", x + keyW, h / 2, theme.text.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

			x = x + keyW + textW + gap
		end
	end

	return panel
end

local HELP = {
	{
		title = "#beatrun.buildmode.help.camera",
		keys = {
			{ "#beatrun.buildmode.key.mmb", "#beatrun.buildmode.hint.flymode" },
			{ "{rmbhold} + {forward} {left} {back} {right}", "#beatrun.buildmode.hint.fly" },
			{ "{up} {down}", "#beatrun.buildmode.hint.updown" },
			{ "{fast}", "#beatrun.buildmode.hint.fast" },
			{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.flyspeed" },
			{ "ALT+{rmb}", "#beatrun.buildmode.hint.orbit" },
			{ "{play}", "#beatrun.buildmode.hint.play" }
		}
	},
	{
		title = "#beatrun.buildmode.help.selection",
		keys = {
			{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.select" },
			{ "CTRL+{lmb}", "#beatrun.buildmode.hint.addselect" },
			{ "#beatrun.buildmode.key.drag", "#beatrun.buildmode.hint.dragobject" },
			{ "CTRL+{drag}", "#beatrun.buildmode.hint.boxselect" },
			{ "{selectall}", "#beatrun.buildmode.hint.selectall" },
			{ "#beatrun.buildmode.key.rmbclick", "#beatrun.buildmode.hint.menu" },
			{ "{move}", "#beatrun.buildmode.hint.move" },
			{ "{rotate}", "#beatrun.buildmode.hint.rotate" },
			{ "CTRL", "#beatrun.buildmode.hint.fine" },
			{ "{axes}", "#beatrun.buildmode.hint.localaxes" },
			{ "{focus}", "#beatrun.buildmode.hint.focus" },
			{ "{copy}", "#beatrun.buildmode.hint.copy" },
			{ "{copymove}", "#beatrun.buildmode.hint.copymove" },
			{ "SHIFT+{drag}", "#beatrun.buildmode.hint.gizmocopy" },
			{ "{floor}", "#beatrun.buildmode.hint.drop" },
			{ "{highlight}", "#beatrun.buildmode.hint.highlight" },
			{ "{delete}", "#beatrun.buildmode.hint.delete" },
			{ "{hide}", "#beatrun.buildmode.action.hide" },
			{ "{lock}", "#beatrun.buildmode.action.lock" },
			{ "{ai}", "#beatrun.buildmode.hint.toggleai" }
		}
	},
	{
		title = "#beatrun.buildmode.help.placing",
		keys = {
			{ "{cycle}+{wheel}", "#beatrun.buildmode.hint.cycle" },
			{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.place" },
			{ "#beatrun.buildmode.key.wheel", "#beatrun.buildmode.hint.rotate" },
			{ "{tiltx} {tiltxback} {tilty} {tiltyback}", "#beatrun.buildmode.hint.tilt" },
			{ "CTRL", "#beatrun.buildmode.hint.fine" },
			{ "{resetangle}", "#beatrun.buildmode.hint.resetangle" },
			{ "{farther} {closer}", "#beatrun.buildmode.hint.distance" },
			{ "ALT", "#beatrun.buildmode.hint.slow" },
			{ "{ai}", "#beatrun.buildmode.hint.placeai" }
		}
	},
	{
		title = "#beatrun.buildmode.help.moving",
		keys = {
			{ "#beatrun.buildmode.key.lmb", "#beatrun.buildmode.hint.confirm" },
			{ "#beatrun.buildmode.key.rmb", "#beatrun.buildmode.hint.cancel" },
			{ "{axis}", "#beatrun.buildmode.hint.axis" }
		}
	},
	{
		title = "#beatrun.buildmode.help.course",
		keys = {
			{ "{checkpoint}", "#beatrun.buildmode.hint.checkpoint" },
			{ "{spawnmenu}", "#beatrun.buildmode.hint.spawnmenusaved" },
			{ "{savebuild}", "#beatrun.buildmode.hint.savebuild" },
			{ "{pastebuild}", "#beatrun.buildmode.hint.pastebuild" }
		}
	},
	{
		title = "#beatrun.buildmode.help.other",
		keys = {
			{ "{list}", "#beatrun.buildmode.hint.list" },
			{ "{hideui}", "#beatrun.buildmode.hint.hideui" },
			{ "{grid}", "#beatrun.buildmode.hint.grid" },
			{ "{anglestep}", "#beatrun.buildmode.hint.anglestep" },
			{ "{facesnap}", "#beatrun.buildmode.hint.facesnap" },
			{ "ALT", "#beatrun.buildmode.hint.nofacesnap" },
			{ "{undo}", "#beatrun.buildmode.hint.undo" },
			{ "{redo}", "#beatrun.buildmode.hint.redo" },
			{ "ESC", "#beatrun.buildmode.hint.deselect" },
			{ "{help}", "#beatrun.buildmode.hint.help" }
		}
	}
}

function BuildModeOpenMenu(ent, x, y)
	if not buildmode_selected[ent] then
		table.Empty(buildmode_selected)

		buildmode_selected[ent] = true
	end

	local menu = DermaMenu()

	local function Add(text, key, onClick) menu:AddOption(L(text) .. "  [" .. BuildModeKeyText(key) .. "]", onClick) end

	Add("#beatrun.buildmode.hint.focus", "focus", BuildModeFocus)
	Add("#beatrun.buildmode.hint.drop", "floor", BuildModeDropToFloor)

	if ent:GetClass() ~= "br_spawn" then Add("#beatrun.buildmode.action.copy", "copy", buildmodeinputs.copy) end
	if ent:GetClass() == "prop_physics" then Add("#beatrun.buildmode.action.highlight", "highlight", buildmodeinputs.highlight) end
	if ent:IsNPC() then Add("#beatrun.buildmode.hint.toggleai", "ai", buildmodeinputs.ai) end

	Add("#beatrun.buildmode.action.delete", "delete", buildmodeinputs.delete)
	Add("#beatrun.buildmode.action.hide", "hide", buildmodeinputs.hide)
	Add("#beatrun.buildmode.action.lock", "lock", buildmodeinputs.lock)

	UI.StyleMenu(menu, "BeatrunEditor")

	menu:Open(x, y)
end

function BuildModeToggleHelp()
	if IsValid(helpPanel) then
		helpPanel:Remove()

		return
	end

	if not BuildMode then return end

	helpPanel = Root()
	helpPanel:SetMouseInputEnabled(false)

	local pad = UI.S(20)
	local columnW = 0
	local rowH = draw.GetFontHeight("BeatrunUISmall") + UI.S(12)
	local titleH = draw.GetFontHeight("BeatrunUI") + UI.S(10)

	local heights = {}
	local x, y, column = pad, pad + draw.GetFontHeight("BeatrunUILarge") + UI.S(16), 1
	local startY = y

	for _, group in ipairs(HELP) do
		local groupH = titleH + #group.keys * rowH + UI.S(14)

		if y + groupH > UI.S(640) and y > startY then
			column = column + 1
			x = x + columnW + pad * 2
			y = startY
			columnW = 0
		end

		local title = UI.MakeLabel(helpPanel, "// " .. string.upper(L(group.title)), "BeatrunUI")
		title:SetPos(x, y)
		title:SizeToContents()

		columnW = math.max(columnW, title:GetWide())

		local ky = y + titleH

		for _, key in ipairs(group.keys) do
			local hint = UI.MakeKeyHint(helpPanel, KeyText(key[1]), key[2])
			hint:SetPos(x, ky)

			columnW = math.max(columnW, hint:GetWide())
			ky = ky + rowH
		end

		y = ky + UI.S(14)
		heights[column] = math.max(heights[column] or 0, y)
	end

	local w = x + columnW + pad
	local h = 0

	for _, colH in pairs(heights) do h = math.max(h, colH) end

	helpPanel:SetSize(w, h + pad)
	helpPanel:Center()

	helpPanel.Paint = function(self, pw, ph)
		local theme = CurrentTheme()

		UI.PaintWindowBackground(self, pw, ph)
		UI.PaintPanel(pw, ph, Color(0, 0, 0, 0), true)

		draw.SimpleText("★ " .. string.upper(L("beatrun.buildmode.help.title")), "BeatrunUILarge", pad, pad, theme.text.primary)
		draw.SimpleText(L("beatrun.buildmode.keys.close"):format(BuildModeKeyText("help")), "BeatrunUISmall", pw - pad, pad + UI.S(6), theme.text.muted, TEXT_ALIGN_RIGHT)
	end
end

local function RemovePanels()
	for _, panel in ipairs(panels) do
		if IsValid(panel) then panel:Remove() end
	end

	table.Empty(panels)
end

local objectList = { query = "", version = "", objects = {}, collapsed = {} }
local objectListHolder = {}
local objectPanel, pendingObject, pendingAdd

local function RequestObjects()
	net.Start("BuildMode_ObjectList")
		net.WriteString(objectList.version)
	net.SendToServer()
end

local LIST_GROUPS = table.Add({ { key = "course", label = "#beatrun.buildmode.help.course" } }, CATEGORIES)

local function ObjectRows()
	local groups, items = {}, {}
	local query = string.lower(objectList.query)

	local function Add(key, name, object, order)
		if query ~= "" and not string.find(string.lower(name), query, 1, true) then return end

		groups[key] = groups[key] or {}

		table.insert(groups[key], { object = object, name = name, order = order })
	end

	for _, object in ipairs(objectList.objects) do
		local id = object.id

		if not items[id] then
			local item = ItemById(buildmode_props_index[id] or id)

			items[id] = {
				name = item and item.name or string.StripExtension(string.GetFileFromFilename(id)),
				category = item and item.category or "custom"
			}
		end

		if object.cpnum then
			Add("course", L("beatrun.buildmode.checkpoint"):format(object.cpnum), object, object.cpnum)
		elseif id == "br_spawn" then
			Add("course", items[id].name, object, 0)
		else
			Add(items[id].category, items[id].name, object, 0)
		end
	end

	local rows = {}

	for _, category in ipairs(LIST_GROUPS) do
		local group = groups[category.key]

		if group then
			table.sort(group, function(a, b)
				if a.order ~= b.order then return a.order < b.order end
				if a.name ~= b.name then return a.name < b.name end

				return a.object.index < b.object.index
			end)

			table.insert(rows, { header = L(category.label) .. " (" .. #group .. ")", key = category.key, items = group })

			if query ~= "" or not objectList.collapsed[category.key] then table.Add(rows, group) end
		end
	end

	return rows
end

net.Receive("BuildMode_ObjectList", function()
	local data = Beatrun_ReadCourseChunk(objectListHolder)
	local received = data and util.JSONToTable(util.Decompress(data), true)
	if not received then return end

	objectList.version = received.version
	objectList.objects = received.objects

	if IsValid(objectPanel) then objectPanel:Rebuild() end
end)

local function SelectObject(object, focus, add)
	local campos, _, camang = BuildModeGetCamera()

	local ent = Entity(object.index)

	if BuildModeIndex ~= 0 then SelectItem(0) end

	-- A far entity isn't on the client until the camera gets there
	if not IsValid(ent) then
		pendingObject = object
		pendingAdd = add
		focus = true
	else
		local owner = BuildModeTakenBy(ent)
		if owner then return BuildModeNotifyTaken(owner) end

		if not add then table.Empty(buildmode_selected) end

		buildmode_selected[ent] = true
	end

	if not focus then return end

	if IsValid(ent) and not ent:IsDormant() then
		BuildModeFocus()
	else
		campos:Set(object.pos - camang:Forward() * 300)
	end
end

local ROW_ICONS = {}
for _, name in ipairs({ "show", "hide", "lock", "unlock" }) do ROW_ICONS[name] = Material("vgui/editor/icons/" .. name .. ".png") end

local function BuildObjectList()
	local panel = Root()
	panel:SetWide(S(270))
	panel:DockPadding(S(12), S(12), S(6), S(8))

	panel.Paint = function(self, w, h) PaintDock(self, w, h) end

	DockTitle(panel, "#beatrun.buildmode.action.list")

	local search = vgui.Create("DButton", panel)
	search:SetText("")
	search:SetTall(S(28))
	search:SetCursor("beam")
	search:Dock(TOP)
	search:DockMargin(0, 0, S(6), S(6))

	search.Paint = function(self, w, h) PaintField(self, w, h, objectList.query, "#beatrun.buildmode.list.search") end

	search.DoClick = function(self)
		OpenFieldEditor(self, "#beatrun.buildmode.list.search", objectList.query, function(value)
			objectList.query = value

			timer.Create("Beatrun_BuildModeListSearch", 0.15, 1, function()
				if IsValid(panel) then panel:Rebuild() end
			end)
		end)
	end

	local showall = UI.MakeButton(panel, L("beatrun.buildmode.action.showall"), "secondary", "BeatrunEditor")
	showall:Dock(BOTTOM)
	showall:DockMargin(0, S(6), S(6), 0)
	showall:SetVisible(false)
	showall.DoClick = BuildModeShowAll

	local scroll = UI.MakeScroll(panel)
	local rows = {}
	local rowH = S(24)
	local lastrow, lastclick, lastselected, anchor

	-- One panel for all rows: a course can have thousands of objects
	local list = scroll:Add("DPanel")
	list:Dock(TOP)

	local function HoveredRow()
		if not list:IsHovered() then return end

		local cx, cy = list:CursorPos()
		local row = rows[math.floor(cy / rowH) + 1]
		local ent = row and row.object and Entity(row.object.index)
		local column = cx > list:GetWide() - rowH and "lock" or cx > list:GetWide() - rowH * 2 and "hide"

		-- A far entity isn't on the client yet
		if not IsValid(ent) then column = nil end

		return row, column, ent
	end

	list.tip = function()
		local _, column, ent = HoveredRow()

		if column == "lock" then return L(BuildModeLocked[ent] and "beatrun.buildmode.action.unlock" or "beatrun.buildmode.action.lock") end
		if column == "hide" then return L(BuildModeHidden[ent] and "beatrun.buildmode.action.show" or "beatrun.buildmode.action.hide") end
	end

	-- Pixel icons are sharp only at their own size or a multiple of it
	local iconsize = rowH > ICON_SIZE and rowH - rowH % ICON_SIZE or rowH

	local function DrawRowIcon(name, x, top, active)
		local theme = CurrentTheme()
		local offset = math.floor((rowH - iconsize) / 2)

		surface.SetDrawColor(active and theme.accent or theme.text.muted)
		surface.SetMaterial(ROW_ICONS[name])
		surface.DrawTexturedRect(x + offset, top + offset, iconsize, iconsize)
	end

	list.Paint = function(self, w)
		local theme = CurrentTheme()
		local hovered = HoveredRow()
		local first = math.floor(scroll:GetVBar():GetScroll() / rowH) + 1

		for i = first, math.min(first + math.ceil(scroll:GetTall() / rowH), #rows) do
			local row = rows[i]
			local top = (i - 1) * rowH

			if row.header then
				local collapsed = objectList.query == "" and objectList.collapsed[row.key]

				draw.SimpleText((collapsed and "+ " or "- ") .. row.header, "BeatrunEditor", 0, top + rowH / 2, row == hovered and theme.text.primary or theme.text.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			else
				local ent = Entity(row.object.index)
				local owner = IsValid(ent) and BuildModeTakenBy(ent)
				local selected = IsValid(ent) and buildmode_selected[ent]

				if selected or row == hovered then
					surface.SetDrawColor(theme.panels.secondary)
					surface.DrawRect(0, top, w, rowH)
				end

				local hidden, locked = BuildModeHidden[ent], BuildModeLocked[ent]
				local color = selected and theme.accent or hidden and theme.text.muted or theme.text.primary

				draw.SimpleText(row.name, "BeatrunEditor", S(20), top + rowH / 2, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

				if IsValid(ent) then
					if hidden or row == hovered then DrawRowIcon(hidden and "hide" or "show", w - rowH * 2, top, hidden) end
					if locked or row == hovered then DrawRowIcon(locked and "lock" or "unlock", w - rowH, top, locked) end
				end

				if owner then draw.SimpleText(owner, "BeatrunEditor", w - rowH * 2 - S(8), top + rowH / 2, theme.text.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER) end
			end
		end
	end

	-- Locked and hidden objects are only selected by a direct click
	local function SelectListed(object)
		local ent = Entity(object.index)

		if BuildModeCanSelect(ent) then buildmode_selected[ent] = true end
	end

	local function SelectRange(from, to, add)
		if BuildModeIndex ~= 0 then SelectItem(0) end
		if not add then table.Empty(buildmode_selected) end

		local first, last

		for i, row in ipairs(rows) do
			if row == to or row.object and row.object.index == from then
				first = first or i
				last = i
			end
		end

		for i = first or 1, last or 0 do
			if rows[i].object then SelectListed(rows[i].object) end
		end
	end

	list.OnMousePressed = function(self, code)
		if code ~= MOUSE_LEFT then return end

		local row, column, ent = HoveredRow()
		if not row then return end

		if column == "lock" then return BuildModeSetLocked(ent, not BuildModeLocked[ent]) end
		if column == "hide" then return BuildModeSetHidden(ent, not BuildModeHidden[ent]) end

		if row.header then
			objectList.collapsed[row.key] = not objectList.collapsed[row.key]
			panel:Rebuild()

			return
		end

		local ctrl = input.IsKeyDown(KEY_LCONTROL)

		if input.IsKeyDown(KEY_LSHIFT) and anchor then
			SelectRange(anchor, row, ctrl)
		else
			if ctrl and IsValid(ent) and buildmode_selected[ent] then
				buildmode_selected[ent] = nil
			else
				SelectObject(row.object, not ctrl and row == lastrow and SysTime() - lastclick < 0.3, ctrl)
			end

			anchor = row.object.index
		end

		lastrow, lastclick = row, SysTime()

		-- The list shouldn't jump after a click in it
		lastselected = next(buildmode_selected)
	end

	-- Everything that matches the search, collapsed groups too
	panel.SelectAll = function()
		if BuildModeIndex ~= 0 then SelectItem(0) end

		table.Empty(buildmode_selected)

		for _, row in ipairs(rows) do
			for _, item in ipairs(row.items or {}) do SelectListed(item.object) end
		end

		lastselected = next(buildmode_selected)
	end

	panel.Rebuild = function()
		rows = ObjectRows()

		list:SetTall(math.max(#rows, 1) * rowH)
	end

	-- Something selected in the scene
	local function ScrollToSelected(index)
		for _, row in ipairs(rows) do
			if row.header and objectList.collapsed[row.key] then
				for _, item in ipairs(row.items) do
					if item.object.index == index then
						objectList.collapsed[row.key] = nil
						panel:Rebuild()

						break
					end
				end
			end
		end

		for i, row in ipairs(rows) do
			if row.object and row.object.index == index then
				local top = (i - 1) * rowH
				local bar = scroll:GetVBar()

				if top < bar:GetScroll() or top + rowH > bar:GetScroll() + scroll:GetTall() then
					scroll:InvalidateLayout(true)
					bar:SetScroll(top - scroll:GetTall() / 2)
				end

				return
			end
		end
	end

	panel.Think = function(self)
		local selected = next(buildmode_selected)
		local changed = next(BuildModeHidden) ~= nil or next(BuildModeLocked) ~= nil

		if changed ~= showall:IsVisible() then
			showall:SetVisible(changed)
			self:InvalidateLayout()
		end

		if selected ~= lastselected then
			lastselected = selected

			if IsValid(selected) then ScrollToSelected(selected:EntIndex()) end
		end

		if (self.nextrequest or 0) < CurTime() then
			self.nextrequest = CurTime() + 1

			RequestObjects()
		end

		local ent = pendingObject and Entity(pendingObject.index)

		if IsValid(ent) then
			local object = pendingObject
			pendingObject = nil

			SelectObject(object, false, pendingAdd)
		end
	end

	objectList.version = ""
	objectPanel = panel

	panel:Rebuild()

	return panel
end

function BuildModeSelectListed()
	if IsValid(objectPanel) and (objectPanel:IsHovered() or objectPanel:IsChildHovered()) then objectPanel:SelectAll() end
end

function BuildModeToggleList()
	ToggleDock("left")
end

function BuildModeToggleUI()
	layout.hidden = not layout.hidden

	ApplyLayout()
end

ApplyLayout = function()
	local top, bottom = docks.toolbar:GetTall(), ScrH() - docks.status:GetTall()

	docks.status:SetPos(0, bottom)

	if layout.bottom then bottom = bottom - docks.bottom:GetTall() end

	docks.bottom:SetPos(0, bottom)
	docks.left:SetPos(0, top)
	docks.left:SetTall(bottom - top)
	docks.right:SetPos(ScrW() - docks.right:GetWide(), top)
	docks.right:SetTall(bottom - top)

	docks.toolbar:SetVisible(not layout.hidden)
	docks.status:SetVisible(not layout.hidden)

	for _, name in ipairs({ "left", "bottom", "right" }) do docks[name]:SetVisible(layout[name] and not layout.hidden) end

	UI.NotifyArea = {
		right = ScrW() - (docks.right:IsVisible() and docks.right:GetWide() or 0) - S(12),
		bottom = (layout.hidden and ScrH() or bottom) - S(12)
	}
end

local function CreatePanels()
	RemovePanels()

	if #catalogue == 0 then BuildCatalogue() end

	docks = {
		toolbar = BuildToolbar(),
		status = BuildStatusBar(),
		left = BuildObjectList(),
		bottom = BuildPalette(),
		right = BuildInspector()
	}

	ApplyLayout()
	BuildTooltip()
end

hook.Add("InitPostEntity", "BuildModeCatalogue", function()
	BuildCatalogue()
end)

hook.Add("BuildModeState", "BMPanel", function(state)
	if state then
		layout.hidden = false

		CreatePanels()
	else
		RemovePanels()

		UI.NotifyArea = nil
	end
end)

hook.Add("OnScreenSizeChanged", "BuildModeHUD_Resize", function()
	CreateEditorFont()

	if BuildMode then CreatePanels() end
end)
