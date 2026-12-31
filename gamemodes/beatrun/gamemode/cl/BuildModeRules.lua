local UI = BeatrunUI
local S, L = UI.S, UI.L

local function SendRule(rule, value)
	if value == Course_Rules[rule.id] then return end

	net.Start("BuildMode_Rule")
		net.WriteString(rule.id)
		net.WriteBool(value ~= nil)
		net.WriteFloat(isbool(value) and (value and 1 or 0) or value or 0)
	net.SendToServer()
end

local function NumberField(row, rule)
	local entry = UI.MakeTextEntry(row, "#beatrun.rules.server")

	local function Show()
		local value = Course_Rules[rule.id]

		entry:SetText(value and tostring(value) or "")
	end

	local function Commit()
		local text = string.Trim(entry:GetValue())
		local value = tonumber(text)

		if text ~= "" and not value then return Show() end

		value = value and math.Clamp(value, rule.min, rule.max)

		entry:SetText(value and tostring(value) or "")
		SendRule(rule, value)
	end

	entry:SetNumeric(true)
	entry.OnEnter = Commit

	entry.OnLoseFocus = function(self)
		DTextEntry.OnLoseFocus(self)
		Commit()
	end

	Show()

	return entry
end

local function ChoiceField(row, rule)
	local combo = UI.MakeComboBox(row)
	local current = Course_Rules[rule.id]
	-- The combo box loses false if it's the data of a choice
	local values = {}

	local function Add(label, value)
		values[combo:AddChoice(L(label), nil, current == value)] = value
	end

	Add("beatrun.rules.server", nil)

	if rule.choices then
		for i, label in ipairs(rule.choices) do Add(label, i - 1) end
	else
		Add("beatrun.rules.on", true)
		Add("beatrun.rules.off", false)
	end

	combo.OnSelect = function(_, index) SendRule(rule, values[index]) end

	return combo
end

function BuildModeOpenRules()
	local window = UI.MakeWindow("#beatrun.rules.title", S(620), S(640))

	local info = UI.MakeLabel(window, "#beatrun.rules.info", "AEUIDefault", CurrentTheme().text.muted)
	info:Dock(TOP)
	info:DockMargin(0, 0, 0, S(12))
	info:SetWrap(true)
	info:SetAutoStretchVertical(true)

	local scroll = UI.MakeScroll(window)

	for _, rule in ipairs(BeatrunRules) do
		local row = scroll:Add("DPanel")
		row:SetTall(S(32))
		row:Dock(TOP)
		row:DockMargin(0, 0, S(10), S(6))
		row.Paint = nil

		local field = (rule.min and not rule.choices and NumberField or ChoiceField)(row, rule)
		field:SetWide(S(230))
		field:Dock(RIGHT)

		UI.MakeLabel(row, rule.label):Dock(FILL)
	end
end
