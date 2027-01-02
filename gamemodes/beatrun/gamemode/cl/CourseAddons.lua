local function MountedAddons()
	local addons = {}

	for _, addon in ipairs(engine.GetAddons()) do
		local id = tostring(addon.wsid or "")
		if addon.mounted and string.match(id, "^[1-9]%d*$") then table.insert(addons, { id = id, title = addon.title }) end
	end

	return addons
end

-- An addon that replaces a model of the game isn't needed for the course
local function IsGameFile(path)
	if file.Exists(path, "garrysmod") or file.Exists(path, "hl2") then return true end

	for _, info in ipairs(engine.GetGames()) do
		if info.mounted and file.Exists(path, info.folder) then return true end
	end

	return false
end

local function SpawnableFiles(spawnable)
	local files = {}
	local _, _, data = BuildModeSpawnable(spawnable.id)
	if not data then return files end

	local models = istable(data.Model) and data.Model or { data.Model }
	for _, model in ipairs(models) do table.insert(files, model) end

	if istable(data.KeyValues) then table.insert(files, data.KeyValues.vehiclescript) end

	for folder, class in pairs({ entities = data.Class, weapons = spawnable.weapon }) do
		if not isstring(class) or class == "" then continue end

		for _, name in ipairs({ ".lua", "/shared.lua", "/init.lua" }) do table.insert(files, "lua/" .. folder .. "/" .. class .. name) end
	end

	return files
end

-- Workshop addons with the models, vehicles and NPCs of the course. The map isn't in the list, the site knows it already
function Beatrun_FindAddons(course)
	local addons, ids = {}, {}
	local checked = {}

	for _, addon in ipairs(MountedAddons()) do
		if not file.Exists("maps/" .. game.GetMap() .. ".bsp", addon.title) then table.insert(addons, addon) end
	end

	local function Check(path)
		if not isstring(path) or path == "" then return end

		path = string.lower(path)
		if checked[path] then return end

		checked[path] = true

		for _, addon in ipairs(addons) do
			if file.Exists(path, addon.title) then
				if not IsGameFile(path) then ids[addon.id] = true end

				return
			end
		end
	end

	for _, prop in ipairs(course.props or {}) do
		if not tonumber(prop.model) and not buildmode_props_index[prop.model] then Check(prop.model) end
	end

	for _, spawnable in ipairs(course.spawnables or {}) do
		for _, path in ipairs(SpawnableFiles(spawnable)) do Check(path) end
	end

	return table.GetKeys(ids)
end

function Beatrun_MissingAddons(ids)
	local mounted, missing = {}, {}

	for _, addon in ipairs(MountedAddons()) do mounted[addon.id] = true end

	for _, id in ipairs(Beatrun_ValidateAddons(ids)) do
		if not mounted[id] then table.insert(missing, id) end
	end

	return missing
end
