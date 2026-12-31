local KEYS_FILE = "beatrun/editorkeys.txt"

local IDLE = { idle = true }
local PLACING = { placing = true }
local MOVING = { moving = true }
local TOOLS = { idle = true, moving = true }
local TILT = { placing = true, moving = true }

-- states - when the key works, always if there are none. nofly - doesn't work while the camera is flying.
-- If two actions fit, the one with more modifiers wins, then the one higher in the list
BuildModeKeyGroups = {
	{
		title = "#beatrun.buildmode.help.selection",
		actions = {
			{ id = "move", key = KEY_W, nofly = true, label = "#beatrun.buildmode.hint.move" },
			{ id = "rotate", key = KEY_E, nofly = true, states = TOOLS, label = "#beatrun.buildmode.hint.rotate" },
			{ id = "axes", key = KEY_X, states = IDLE, label = "#beatrun.buildmode.hint.localaxes" },
			{ id = "selectall", key = KEY_A, ctrl = true, nofly = true, label = "#beatrun.buildmode.hint.selectall" },
			{ id = "focus", key = KEY_F, label = "#beatrun.buildmode.hint.focus" },
			{ id = "copymove", key = KEY_D, shift = true, nofly = true, label = "#beatrun.buildmode.hint.copymove" },
			{ id = "copy", key = KEY_D, ctrl = true, nofly = true, label = "#beatrun.buildmode.hint.copy" },
			{ id = "floor", key = KEY_END, label = "#beatrun.buildmode.hint.drop" },
			{ id = "highlight", key = KEY_T, label = "#beatrun.buildmode.hint.highlight" },
			{ id = "delete", key = KEY_DELETE, label = "#beatrun.buildmode.hint.delete" },
			{ id = "hide", key = KEY_H, shift = true, nofly = true, label = "#beatrun.buildmode.action.hide" },
			{ id = "lock", key = KEY_L, shift = true, nofly = true, label = "#beatrun.buildmode.action.lock" },
			{ id = "ai", key = KEY_I, label = "#beatrun.buildmode.hint.toggleai" }
		}
	},
	{
		title = "#beatrun.buildmode.help.placing",
		actions = {
			{ id = "cycle", key = KEY_E, states = PLACING, label = "#beatrun.buildmode.keys.cycle" },
			{ id = "tiltx", key = KEY_X, states = TILT, label = "#beatrun.buildmode.keys.tiltx" },
			{ id = "tiltxback", key = KEY_C, states = TILT, label = "#beatrun.buildmode.keys.tiltxback" },
			{ id = "tilty", key = KEY_V, states = TILT, label = "#beatrun.buildmode.keys.tilty" },
			{ id = "tiltyback", key = KEY_B, states = TILT, label = "#beatrun.buildmode.keys.tiltyback" },
			{ id = "resetangle", key = KEY_R, states = PLACING, label = "#beatrun.buildmode.hint.resetangle" },
			{ id = "farther", key = KEY_EQUAL, states = PLACING, label = "#beatrun.buildmode.keys.farther" },
			{ id = "closer", key = KEY_MINUS, states = PLACING, label = "#beatrun.buildmode.keys.closer" },
			{ id = "ring", key = KEY_O, states = PLACING, label = "#beatrun.buildmode.hint.ring" }
		}
	},
	{
		title = "#beatrun.buildmode.help.moving",
		actions = {
			{ id = "axis", key = KEY_R, states = MOVING, label = "#beatrun.buildmode.hint.axis" }
		}
	},
	{
		title = "#beatrun.buildmode.help.course",
		actions = {
			{ id = "play", key = KEY_P, label = "#beatrun.buildmode.hint.play" },
			{ id = "checkpoint", key = KEY_G, label = "#beatrun.buildmode.hint.checkpoint" },
			{ id = "savebuild", key = KEY_PAD_MINUS, label = "#beatrun.buildmode.hint.savebuild" },
			{ id = "pastebuild", key = KEY_PAD_PLUS, label = "#beatrun.buildmode.hint.pastebuild" }
		}
	},
	{
		title = "#beatrun.buildmode.help.other",
		actions = {
			{ id = "list", key = KEY_L, label = "#beatrun.buildmode.hint.list" },
			{ id = "hideui", key = KEY_SPACE, ctrl = true, nofly = true, label = "#beatrun.buildmode.hint.hideui" },
			{ id = "grid", key = KEY_N, label = "#beatrun.buildmode.hint.grid" },
			{ id = "anglestep", key = KEY_M, label = "#beatrun.buildmode.hint.anglestep" },
			{ id = "facesnap", key = KEY_J, label = "#beatrun.buildmode.hint.facesnap" },
			{ id = "undo", key = KEY_Z, ctrl = true, label = "#beatrun.buildmode.hint.undo" },
			{ id = "redo", key = KEY_Y, ctrl = true, label = "#beatrun.buildmode.hint.redo" },
			{ id = "help", key = KEY_H, label = "#beatrun.buildmode.hint.help" }
		}
	}
}

-- The camera uses the game's own movement keys, the second value is for when nothing is bound
local FLY_KEYS = {
	forward = { "+forward", KEY_W },
	back = { "+back", KEY_S },
	left = { "+moveleft", KEY_A },
	right = { "+moveright", KEY_D },
	up = { "+jump", KEY_SPACE },
	down = { "+duck", KEY_LCONTROL },
	fast = { "+speed", KEY_LSHIFT }
}

local actions, byid = {}, {}

for _, group in ipairs(BuildModeKeyGroups) do
	for _, action in ipairs(group.actions) do
		table.insert(actions, action)

		byid[action.id] = action
	end
end

local custom = util.JSONToTable(file.Read(KEYS_FILE, "DATA") or "") or {}

for id, bind in pairs(custom) do
	if not istable(bind) or not isnumber(bind.key) then custom[id] = nil end
end

local function SaveBinds()
	file.CreateDir("beatrun")
	file.Write(KEYS_FILE, util.TableToJSON(custom))
end

function BuildModeGetBind(id)
	return custom[id] or byid[id]
end

-- Without a key goes back to the default one
function BuildModeSetBind(id, key, ctrl, shift)
	custom[id] = key and { key = key, ctrl = ctrl, shift = shift } or nil

	SaveBinds()
end

function BuildModeResetBinds()
	table.Empty(custom)

	SaveBinds()
end

function BuildModeFlyKey(name)
	local bind = FLY_KEYS[name]
	local key = input.LookupBinding(bind[1])
	local code = key and input.GetKeyCode(key) or 0

	-- The wheel can't be held
	return code > 0 and code <= MOUSE_5 and code or bind[2]
end

local function IsFlyKey(code)
	for name in pairs(FLY_KEYS) do
		if BuildModeFlyKey(name) == code then return true end
	end

	return false
end

function BuildModeCtrlDown()
	return input.IsKeyDown(KEY_LCONTROL) or input.IsKeyDown(KEY_RCONTROL)
end

function BuildModeShiftDown()
	return input.IsKeyDown(KEY_LSHIFT) or input.IsKeyDown(KEY_RSHIFT)
end

local function Modifiers(bind)
	return (bind.ctrl and 1 or 0) + (bind.shift and 1 or 0)
end

local function IsAvailable(action, bind)
	if bind.ctrl and not BuildModeCtrlDown() or bind.shift and not BuildModeShiftDown() then return false end

	local state = BuildModeGetState()
	if state.camera and (action.nofly or IsFlyKey(bind.key)) then return false end

	return not action.states or action.states[state.dragging and "moving" or BuildModeIndex ~= 0 and "placing" or "idle"] == true
end

local function Wins(action, bind)
	if not IsAvailable(action, bind) then return false end

	local modifiers = Modifiers(bind)
	local higher = true

	for _, other in ipairs(actions) do
		if other == action then
			higher = false

			continue
		end

		local otherbind = BuildModeGetBind(other.id)
		local difference = Modifiers(otherbind) - modifiers

		if otherbind.key == bind.key and (difference > 0 or difference == 0 and higher) and IsAvailable(other, otherbind) then return false end
	end

	return true
end

function BuildModeKeyDown(id)
	local bind = BuildModeGetBind(id)

	return input.IsKeyDown(bind.key) and Wins(byid[id], bind)
end

-- Works only in StartCommand and other movement hooks, like input.WasKeyPressed. Backspace is a second Delete
function BuildModeKeyPressed(id)
	local bind = BuildModeGetBind(id)
	local pressed = input.WasKeyPressed(bind.key) or bind.key == KEY_DELETE and input.WasKeyPressed(KEY_BACKSPACE)

	return pressed and Wins(byid[id], bind)
end

-- Another action on the same keys that can get in the way
function BuildModeKeyConflict(id)
	local action, bind = byid[id], BuildModeGetBind(id)

	for _, other in ipairs(actions) do
		local otherbind = BuildModeGetBind(other.id)

		if other == action or otherbind.key ~= bind.key or tobool(otherbind.ctrl) ~= tobool(bind.ctrl) or tobool(otherbind.shift) ~= tobool(bind.shift) then continue end
		if not action.states or not other.states then return other end

		for state in pairs(action.states) do
			if other.states[state] then return other end
		end
	end
end

local function KeyName(code)
	local name = string.upper(input.GetKeyName(code) or "?")

	return (string.gsub(string.gsub(string.gsub(name, "^KP_MINUS$", "NUM -"), "^KP_PLUS$", "NUM +"), "^KP_", "NUM "))
end

-- An action, a flying key or the spawn menu, nil for anything else
function BuildModeKeyText(id)
	if id == "spawnmenu" then return string.upper(input.LookupBinding("+menu") or "Q") end
	if FLY_KEYS[id] then return KeyName(BuildModeFlyKey(id)) end
	if not byid[id] then return end

	local bind = BuildModeGetBind(id)

	return (bind.ctrl and "CTRL+" or "") .. (bind.shift and "SHIFT+" or "") .. KeyName(bind.key)
end
