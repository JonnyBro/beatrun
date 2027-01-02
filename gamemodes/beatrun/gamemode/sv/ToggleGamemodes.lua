util.AddNetworkString("Beatrun_ToggleGamemode")

net.Receive("Beatrun_ToggleGamemode", function(_, ply)
	if not ply:IsAdmin() then return end

	local key = string.lower(net.ReadString())
	local running = Beatrun_GetGamemode()

	if running then
		if running.key == key then Beatrun_StopGamemode() end

		return
	end

	for _, mode in ipairs(BeatrunGamemodes) do
		if mode.key == key then return Beatrun_StartGamemode(mode, ply) end
	end
end)
