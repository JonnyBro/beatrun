XP_floatingxp = {}

local isSingleOrP2p = not game.IsDedicated()
local meta = FindMetaTable("Player")

function meta:GetLevel()
	if isSingleOrP2p then return self.Level or 1 end

	return self:GetNW2Int("Beatrun_Level", 1)
end

function meta:GetXP()
	if isSingleOrP2p then return self.XP or 0 end

	return self:GetNW2Int("Beatrun_XP", 0)
end

function meta:GetLevelRatio()
	local lastratio = CalcXPForNextLevel(self:GetLevel() - 1)

	return (self:GetXP() - lastratio) / (CalcXPForNextLevel(self:GetLevel()) - lastratio)
end

function meta:LevelUp()
	if not isSingleOrP2p then return end

	local i = 0

	while self:GetLevelRatio() >= 1 do
		self:SetLevel(self:GetLevel() + 1)

		i = i + 1

		if i > 1000 then break end
	end

	if i > 0 then self:EmitSound("mirrorsedge/ui/me_ui_challenge_end_success.ogg", 35, 100 + math.random(-5, 5)) end
end

function meta:SetLevel(level)
	if not isSingleOrP2p then return end

	self.Level = level
	self.XP = CalcXPForNextLevel(level - 1)
end

function meta:SetXP(xp)
	if not isSingleOrP2p then return end

	self.XP = xp

	self:LevelUp()
end

function meta:AddXP(xp)
	if not isSingleOrP2p then return end

	self.XP = math.Round((self.XP or 0) + xp)

	self:LevelUp()

	if xp > 0 then XP_floatingxp[CurTime() + 2] = "+" .. xp end
end

if isSingleOrP2p then
	function Beatrun_SaveXP()
		local ply = LocalPlayer()
		-- Leaving before the XP is loaded would save zeros
		if not ply.XP then return end

		local data = util.TableToJSON({ ply:GetXP() or 0, ply:GetLevel() or 1 })
		local compressed = util.Compress(data)

		file.CreateDir("beatrun/local")
		file.Write("beatrun/local/xp.txt", compressed)
	end

	function Beatrun_LoadXP()
		local ply = LocalPlayer()
		local data = file.Read("beatrun/local/xp.txt", "DATA")

		local saved = data and util.JSONToTable(util.Decompress(data) or "")

		if saved and isnumber(saved[1]) and isnumber(saved[2]) then
			ply:SetLevel(saved[2])
			ply:SetXP(saved[1])
		else
			if data then
				file.Write("beatrun/local/xp_broken.txt", data)
				print("[BR] Couldn't read xp.txt, its copy is saved to data/beatrun/local/xp_broken.txt")
			end

			ply:SetLevel(1)
			ply:SetXP(0)
		end

		-- Started here, or it could save before the XP is loaded
		timer.Create("Beatrun_SaveXP", 120, 0, Beatrun_SaveXP)
	end

	hook.Add("ShutDown", "Beatrun_SaveXP", Beatrun_SaveXP)
	hook.Add("InitPostEntity", "Beatrun_LoadXP", Beatrun_LoadXP)
else
	net.Receive("Beatrun_FloatingXP", function()
		local xp = net.ReadInt(32)
		if xp > 0 then XP_floatingxp[CurTime() + 2] = "+" .. xp end
	end)

	net.Receive("Beatrun_LevelUpSound", function() LocalPlayer():EmitSound("mirrorsedge/ui/me_ui_challenge_end_success.ogg", 35, 100 + math.random(-5, 5)) end)
end
