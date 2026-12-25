BEATRUN_SHARED = BEATRUN_SHARED or {}

DeriveGamemode("sandbox")

GM.Name = "Beatrun"
GM.Author = "N/A"
GM.Email = "N/A"
GM.Website = "https://github.com/JonnyBro/beatrun"

include("player_class/player_beatrun.lua")

-- "GAME" lists the player's own copy of the addon, "LUA" lists what the server has sent
for _, v in ipairs(file.Find("beatrun/gamemode/sh/*.lua", "LUA", "nameasc")) do
	AddCSLuaFile("sh/" .. v)
	include("sh/" .. v)
end