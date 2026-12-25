include("shared.lua")

for _, v in ipairs(file.Find("beatrun/gamemode/cl/*.lua", "LUA")) do
	include("cl/" .. v)
end