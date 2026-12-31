local pos, ang = Vector(1, 2, 3), Angle(0, 90, 0)

local function Course(props, cps, entities)
	return { props or {}, cps or {}, pos, 90, "Test", entities or {}, 325, {} }
end

local function Ladder(height)
	return { ent = "br_ladder", pos = pos, ang = ang, LadderHeight = height }
end

local function Validate(course)
	return Beatrun_ValidateCourse(Beatrun_UnpackCourse(course))
end

local function Dropped(course)
	local valid = Validate(course)

	return valid and valid.dropped
end

local function Speed(value)
	local course = Course()
	course[7] = value

	return Validate(course).speed
end

local function Spawnables(...)
	local course = Course()
	course[8] = { ... }

	return Validate(course)
end

-- Written by hand and not by TableToJSON, so a change of the format can't fix both sides at once.
-- Old courses have no last two fields and keep their checkpoints in the entities too
local OLD_COURSE = [=[[
	[{"model":1,"pos":"[1 2 3]","ang":"{0 90 0}"},{"model":"models/hunter/blocks/cube1x1x1.mdl","pos":"[4 5 6]","ang":"{0 0 0}","hr":true}],
	["[10 0 0]","[20 0 0]"],
	"[7 8 9]", 45, "Old course",
	[
		{"ent":"tt_cp","pos":"[10 0 0]","ang":"{0 0 0}"},
		{"ent":"br_zipline","pos":"[0 0 0]","ang":"{0 0 0}","StartPos":"[1 0 0]","EndPos":"[2 0 0]"},
		{"ent":"br_balance","pos":"[0 0 0]","ang":"{0 0 0}","BalanceLength":100}
	]
]]=]

local tests = {
	{ "old course reads the same", function()
		local course = Beatrun_CheckCourseData(OLD_COURSE)
		local first, second = course.props[1], course.props[2]
		local zipline, balance = course.entities[2], course.entities[3]

		return course.dropped == 0 and course.name == "Old course" and course.pos == Vector(7, 8, 9) and course.ang == 45 and course.speed == 325
			and #course.props == 2 and first.model == buildmode_props[1] and first.pos == pos and first.ang == ang and first.hr == false
			and second.model == "models/hunter/blocks/cube1x1x1.mdl" and second.hr == true
			and #course.cps == 2 and course.cps[1].pos == Vector(10, 0, 0) and course.cps[2].pos == Vector(20, 0, 0) and course.cps[1].tall and course.cps[1].ang == Angle()
			and #course.entities == 3 and zipline.StartPos == Vector(1, 0, 0) and zipline.EndPos == Vector(2, 0, 0) and zipline.TwoWay == false
			and balance.BalanceLength == 100 and #course.spawnables == 0
	end },
	{ "speed limit", function()
		return Speed(nil) == 325 and Speed(0) == 0 and Speed(-5) == 0 and Speed(100) == 325 and Speed(400.7) == 400 and Speed(5000) == 1000 and Speed(0 / 0) == 325
	end },
	{ "vehicle", function()
		local id = "vehicle:" .. next(list.Get("Vehicles"))
		local course = Spawnables({ id = id, pos = pos, ang = ang, weapon = "bad weapon;", noai = 1 })
		local vehicle = course.spawnables[1]

		return course.dropped == 0 and vehicle.id == id and vehicle.weapon == nil and vehicle.noai == false
	end },
	{ "unknown NPC", function() return Spawnables({ id = "npc:beatrun_no_such_npc", pos = pos, ang = ang }).dropped == 1 end },
	{ "zipline without an end", function() return Dropped(Course(nil, nil, { { ent = "br_zipline", pos = pos, ang = ang, StartPos = pos } })) == 1 end },
	{ "prop outside of the world", function() return Dropped(Course({ { model = 1, pos = Vector(1e6, 0, 0), ang = ang } })) == 1 end },
	{ "no start position", function() return Validate({ {}, {} }) == nil end },
	{ "long name", function()
		local course = Course()
		course[5] = string.rep("a", 200)

		return #Validate(course).name == 128
	end },
	{ "too many elements", function()
		local props = {}
		for i = 1, 4000 do props[i] = { model = 1, pos = pos, ang = ang } end

		local entities = {}
		for i = 1, 97 do entities[i] = Ladder(50) end

		return Validate(Course(props, nil, entities)) == nil
	end },
	{ "saved course survives parsing", function()
		local json = util.TableToJSON(Course({ { model = 1, pos = pos, ang = ang } }, { pos }, { Ladder(50) }))
		local course = Beatrun_CheckCourseData(util.Compress(json))

		return course and course.dropped == 0 and #course.props == 1 and #course.cps == 1 and #course.entities == 1 and course.pos == pos
	end },
	{ "new course survives saving", function()
		local json = Beatrun_EncodeCourse({
			name = "New",
			map = "gm_construct",
			mapversion = 5,
			props = { { model = 1, pos = pos, ang = ang } },
			cps = { pos },
			pos = pos,
			ang = 90,
			entities = { Ladder(50) },
			speed = 400,
			spawnables = {}
		})
		local course = Beatrun_CheckCourseData(util.Compress(json))

		return course.dropped == 0 and course.name == "New" and course.map == "gm_construct" and course.mapversion == 5 and course.version == 2
			and #course.props == 1 and #course.cps == 1 and #course.entities == 1 and course.pos == pos and course.ang == 90 and course.speed == 400
	end },
	{ "old course keeps its ID and content after an update", function()
		local old, id = Beatrun_DecodeCourse(OLD_COURSE)
		local new, newid = Beatrun_DecodeCourse(Beatrun_EncodeCourse({ name = "Renamed", map = "gm_construct" }, old.inner))
		local course = Beatrun_ValidateCourse(new)

		return old.version == 1 and id == util.CRC(OLD_COURSE) and newid == id and new.version == 2
			and course.name == "Renamed" and course.map == "gm_construct" and #course.props == 2 and #course.cps == 2 and #course.entities == 3
	end },
	{ "rename keeps the ID", function()
		local first = Beatrun_UnpackCourse(Course({ { model = 1, pos = pos, ang = ang } }, { pos }))
		local decoded, id = Beatrun_DecodeCourse(Beatrun_EncodeCourse(first))

		decoded.name = "Renamed"

		return select(2, Beatrun_DecodeCourse(Beatrun_EncodeCourse(decoded, decoded.inner))) == id
	end },
	{ "low, tilted and ring checkpoints", function()
		local json = Beatrun_EncodeCourse({ name = "New", props = {}, cps = { pos, { pos = pos }, { pos = pos, ang = ang, tall = true }, { pos = pos, ring = true } }, pos = pos, ang = 0, entities = {} })
		local cps = Beatrun_CheckCourseData(json).cps

		return #cps == 4 and cps[1].tall and not cps[2].tall and cps[2].pos == pos and cps[2].ang == Angle() and cps[3].tall and cps[3].ang == ang
			and cps[4].ring and not cps[4].tall and not cps[3].ring
	end },
	{ "checkpoint without a position", function() return Validate(Course(nil, { { ang = ang } })) == nil end },
	{ "course from a newer version", function() return Beatrun_DecodeCourse("{\"version\":3,\"course\":\"[]\"}") == nil end },
	{ "new course without content", function() return Beatrun_CheckCourseData("{\"version\":2,\"name\":\"Test\"}") == nil end },
	{ "course without the newer fields", function() return Dropped({ {}, { pos }, pos, 90, "Test", {} }) == 0 end },
	{ "author time", function()
		local function Read(time) return Beatrun_CheckCourseData(Beatrun_EncodeCourse({ name = "New", authortime = time }, util.TableToJSON(Course()))).authortime end

		return math.abs(Read(1234.567) - 1234.567) < 0.0005 and Read(-1) == nil and Read(1e9) == nil and Read("43") == nil
	end },
	{ "addons", function()
		local ids = { "104691717", "104691717", 5, "../x", string.rep("1", 30), "3312555901" }
		local json = Beatrun_EncodeCourse({ name = "New", addons = ids }, util.TableToJSON(Course()))
		local addons = Beatrun_CheckCourseData(json).addons

		return #addons == 2 and addons[1] == "104691717" and addons[2] == "3312555901" and #Beatrun_CheckCourseData(OLD_COURSE).addons == 0
	end },
	{ "rules", function()
		local json = Beatrun_EncodeCourse({ name = "New", props = {}, cps = { pos }, pos = pos, ang = 0, entities = {}, rules = { gravity = 300, dropkick = false, kickGlitch = 1, unknown = 5, sideStep = 1, airAccelerate = 1e9 } })
		local rules = Beatrun_CheckCourseData(json).rules

		return rules.gravity == 300 and rules.dropkick == false and rules.kickGlitch == 1 and rules.unknown == nil and rules.sideStep == nil and rules.airAccelerate == nil
			and next(Beatrun_CheckCourseData(OLD_COURSE).rules) == nil and next(Beatrun_ValidateRules({ gravity = 0 / 0, kickGlitch = 1.5 })) == nil
	end },
	{ "medals", function()
		return Beatrun_GetMedal(50, 50) == 1 and Beatrun_GetMedal(53, 50) == 2 and Beatrun_GetMedal(53.1, 50) == 3 and Beatrun_GetMedal(75, 50) == 4
			and Beatrun_GetMedal(75.1, 50) == nil and Beatrun_GetMedal(2.4, 2.06) == 3 and Beatrun_GetMedal(50, 0) == nil and Beatrun_GetMedal(nil, 50) == nil
	end },
	{ "jump pad", function()
		local function Pad(power) return Dropped(Course(nil, nil, { { ent = "br_jumppad", pos = pos, ang = ang, Power = power } })) end

		return Pad(500) == 0 and Pad(nil) == 1 and Pad(1e9) == 1 and Pad(0 / 0) == 1
	end },
	{ "short ladder", function() return Dropped(Course(nil, nil, { Ladder(-20) })) == 0 end },
	{ "huge ladder", function() return Dropped(Course(nil, nil, { Ladder(1e9) })) == 1 end },
	{ "NaN ladder", function() return Dropped(Course(nil, nil, { Ladder(0 / 0) })) == 1 end },
	{ "unknown entity", function() return Dropped(Course(nil, nil, { { ent = "prop_physics", pos = pos, ang = ang } })) == 1 end },
	{ "model outside of models/", function() return Dropped(Course({ { model = "../a.mdl", pos = pos, ang = ang } })) == 1 end },
	{ "NaN checkpoint", function() return Validate(Course(nil, { Vector(0 / 0, 0, 0) })) == nil end },
	{ "too many checkpoints", function()
		local cps = {}
		for i = 1, 513 do cps[i] = pos end

		return Validate(Course(nil, cps)) == nil
	end },
	{ "deep nesting", function() return Beatrun_ParseCourse(string.rep("[", 9) .. string.rep("]", 9)) == nil end },
	{ "comments in JSON", function() return Beatrun_ParseCourse("[/* */]") == nil end },
	{ "not a course", function() return Beatrun_CheckCourseData("garbage") == nil end }
}

local function CheckFiles()
	local count, rejected = 0, 0
	local _, maps = file.Find("beatrun/courses/*", "DATA")

	for _, map in ipairs(maps or {}) do
		local dir = "beatrun/courses/" .. map .. "/"

		for _, filename in ipairs(file.Find(dir .. "*.txt", "DATA")) do
			local course, err = Beatrun_CheckCourseData(file.Read(dir .. filename, "DATA"))

			count = count + 1

			if not course then
				rejected = rejected + 1

				print("[BR] Rejected: " .. dir .. filename .. " - " .. err)
			elseif course.dropped > 0 then
				print(string.format("[BR] %s%s: %d elements dropped, their addons may be missing", dir, filename, course.dropped))
			end
		end
	end

	print(string.format("[BR] Course files: %d checked, %d rejected", count, rejected))
end

concommand.Add("beatrun_testcourses", function(ply)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end

	local failed = 0

	for _, test in ipairs(tests) do
		local ok, result = pcall(test[2])

		if not ok or not result then
			failed = failed + 1

			print("[BR] FAILED: " .. test[1] .. (ok and "" or " - " .. result))
		end
	end

	print(string.format("[BR] Course tests: %d passed, %d failed", #tests - failed, failed))

	CheckFiles()
end)
