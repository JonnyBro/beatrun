BeatrunGamemodes = {
	{
		key = "datatheft",
		global = "GM_DATATHEFT",
		name = "Data Theft",
		label = "#beatrun.toolsmenu.gamemodes.datatheft",
		desc = "#beatrun.gamemodes.datatheft.desc",
		start = "Beatrun_StartDataTheft",
		stop = "Beatrun_StopDataTheft",
		votealias = "dt",
		armed = true,
		blocknoclip = true
	},
	{
		key = "deathmatch",
		global = "GM_DEATHMATCH",
		name = "Deathmatch",
		label = "#beatrun.toolsmenu.gamemodes.deathmatch",
		desc = "#beatrun.gamemodes.deathmatch.desc",
		start = "Beatrun_StartDeathmatch",
		stop = "Beatrun_StopDeathmatch",
		votealias = "dm",
		armed = true,
		blocknoclip = true
	},
	{
		key = "infection",
		global = "GM_INFECTION",
		name = "Infection",
		label = "#beatrun.toolsmenu.gamemodes.infection",
		desc = "#beatrun.gamemodes.infection.desc",
		start = "Beatrun_StartInfection",
		stop = "Beatrun_StopInfection",
		minplayers = 2,
		votealias = "infect",
		blocknoclip = true
	},
	{
		key = "eventmode",
		global = "GM_EVENTMODE",
		name = "Event mode",
		label = "#beatrun.toolsmenu.gamemodes.eventmode",
		desc = "#beatrun.gamemodes.eventmode.desc",
		start = "Beatrun_StartEventmode",
		stop = "Beatrun_StopEventmode",
		minplayers = 2
	}
}

function Beatrun_GetGamemode()
	for _, mode in ipairs(BeatrunGamemodes) do
		if GetGlobalBool(mode.global) then return mode end
	end
end

function Beatrun_IsArmedGamemode()
	local mode = Beatrun_GetGamemode()

	return mode ~= nil and mode.armed == true
end

if SERVER then
	function Beatrun_StartGamemode(mode, ply)
		return _G[mode.start](ply)
	end

	function Beatrun_StopGamemode()
		local mode = Beatrun_GetGamemode()
		if mode then _G[mode.stop]() end
	end

	function Beatrun_LeaveNoclip(ply)
		if ply:GetMoveType() ~= MOVETYPE_NOCLIP then return end

		ply:SetMoveType(MOVETYPE_WALK)
		ply:Spawn()
	end
end
