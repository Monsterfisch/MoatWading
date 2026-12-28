--[[
  Moat Wading

  Foot soldiers can walk through moats. They move slowly there, like in a marsh. Knights,
  horse archers, siege engines, workers and animals stay blocked, as in the normal game.
  Player and AI units follow the same rules.

  How it works (addresses are the vanilla build's; every site is found by pattern):

  1. Moat water is tile flag 0x40000000. The game already knows how to route a unit that
     stands in a moat: setDestinationForUnit sets PathFindingState.climbIsIllegal, and
     doPathfinding then skips its area test and searches with
     findPathUsingClimbingWithHeightMargin16, which follows path links and also steps
     between land and moat water.
     setDestinationForUnit is hooked where its land route test has failed (no area route,
     VAN 0x53D6E5): a foot soldier gets that same moat mode and the search runs. If it finds
     nothing, the order fails as before. Routes that exist on land are left alone.

  2. That moat search gives up 120 steps from the start (cmp eax, 0x78). It is raised, and the
     search counts time: a step in the water takes as many steps as it is slower than on land.
     The probe compares its quickest route with the quickest one that stays dry.

  3. calculateUnitMovementSpeed already slows units on water like in a marsh (bigger delay),
     building up over three updates. A foot soldier in moat water, or stepping into it, gets
     the full marsh delay at once, times 100 / wadeSpeed (% of marsh speed; heavyWadeSpeed for
     pikemen, swordsmen, Arabian swordsmen and the lord).

  4. AI walls through moats (aiWalls). recomputeAttackInfo builds the AI's list of enemy walls
     to hack at; a wall counts only when the tile in front of it lies in an area the attackers
     can reach, and moat water has area 0. Its area test there is wrapped: a neighbour in moat
     water counts when the game's own moat flood (canNavigateFunctionReturnsArea) reaches a
     shore connected to the attackers' area. The rest of the game's checks (height, free
     spot, wall owner) still apply.
     Two guards keep units alive and moving: findEnemyWalls gives moat spots only to foot
     soldiers (knights and siege towers take land spots as before), and when a foot soldier
     cannot find a way to its moat spot assignAttackTargetsForTribe no longer removes the
     unit (the game does that for a failed wall order); the spot is put on hold for
     HOLD_TICKS instead. Moat diggers, ladders, siege engines and tents use other lists and
     are not touched.

  5. Move orders (giveTribeMoveInstruction, player and AI alike) test areas for the whole group
     before any unit searches a route: a target with no land route was swapped for the
     nearest reachable spot (the group stopped at the moat), and a click on moat water was
     dropped. For a group led by a foot soldier both now take the game's own branch for a
     group standing in a moat: every unit is sent to the tile itself and wades there (1).
     Knights in such a group cannot wade and stay where they are.

  6. The move cursor (which also sends the player's order) tests the land route for the
     first selected soldier; with none it shows "can't go there" and a click sends nothing,
     so 5 never ran for the player. A foot soldier now passes for moat water and open
     ground. A spot that wading cannot reach either gets the order, and the units stay put.
]]

local templates = require("templates")

local MODULE_NAME = "moat-wading"

local DEFAULTS = {
  enabled = false,
  wadeSpeed = 50,
  heavyWadeSpeed = 33,
  detour = 300,
  aiWalls = false,
  fillMoats = false,
  logOrders = false,
}

-- Foot soldiers: tunneler, European archer, crossbowman, spearman, pikeman, maceman,
-- swordsman, ladderman, engineer, monk, lord, Arabian archer, slave, slinger, assassin,
-- Arabian swordsman, fire thrower. Not: knights (28), horse archers (74), siege engines,
-- workers, traders, animals.
local WADER_TYPES = { 5, 22, 23, 24, 25, 26, 27, 29, 30, 37, 55, 70, 71, 72, 73, 75, 76 }
-- Units the game lets dig and fill moats (its own list in giveTribeAnInstruction's dig orders):
-- European archer, spearman, pikeman, maceman, engineer, slave.
local DIGGER_TYPES = { 22, 24, 25, 26, 30, 71 }
-- Filling instead of wading. A digger about to step from land into an enemy's finished moat is
-- stopped and given the game's own fill order: findNearestFriendlyMoatTileForDigging(player,
-- unit, 2) only takes moat entries (tile map + MOAT_ENTRIES, 16 bytes each: +0 tile, +0xC owner,
-- +0xE state, 2 = finished, +0xF filled %) of another team (TEAMS, a dword per player).
local AOB_OWNED_MOAT = "8B 91 ? ? ? ? B8 01 00 00 00 3B D0 56 7E ? 8B 74 24 08 81 C1 ? ? ? ? 8D 9B 00 00 00 00 80 79 0C 00"
local AOB_FILL_SEARCH = "83 EC 18 53 8B 5C 24 24 69 DB 90 04 00 00 0F BF 93"
local FILL_SEARCH_ENTRIES = { 0x65, { 0x8D, 0xB5 } }      -- lea esi, [ebp + entries]
local FILL_SEARCH_TEAMS = { 0x7D, { 0x8B, 0x14, 0x85 } }  -- mov edx, [eax*4 + teams]
local AOB_DIGGABLE = "8B 44 24 04 56 8B F0 69 F6 90 04 00 00 57 6A 02 50"
local DIGGABLE_TILE_MAP = { 0x1B, { 0xB9 } }              -- mov ecx, tile map
-- Unit fields, relative to UnitsState + unit * 0x490: the owner, the four the game clears to stop
-- a walk (makeUnitStopWalkingByClearingPathProgressState), the behaviour (0 = idle, which looks
-- for dig and fill work) and what giveTribeAnInstruction's dig and fill orders write.
local UNIT_OWNER = 0x6AA
local FILL_FIELDS = { STOP_1 = 0x70E, STOP_2 = 0x710, STOP_3 = 0x8E6, STOP_4 = 0x8A8,
  BEHAVIOUR = 0x8D4, ORDER = 0x9B0, TARGET_X = 0x9FC, TARGET_Y = 0x9FE, DEST_X = 0x924,
  DEST_Y = 0x926, JOB = 0x9BC, CLEAR_1 = 0x95A, CLEAR_2 = 0x704, CLEAR_3 = 0x706 }
local ORDER_FILL = 7
-- Heavy armour (slower in a moat): pikeman, swordsman, lord, Arabian swordsman.
local HEAVY_TYPES = { 25, 27, 55, 75 }
local MARSH_DELAY = 6          -- what the game adds once a unit has sunk into a marsh
local NEXT_TILE = 0x6F8        -- unit field: the tile it is stepping onto
local TYPE_COUNT = 128
local REACH = 0x7FFF
local TILES = 0x13A10          -- tiles in the game's tile layers (both exes)
local HOLD_TICKS = 6000        -- a moat spot nobody could reach is skipped this long

-- Unit fields, relative to UnitsState + unit * 0x490 (the same in both exes): the type, and
-- where setDestinationForUnit stores the land route test's result
-- (calculateCanPlayerUnitsNavigateToAreaFromArea: 0 = no route). Fixed offsets, not read
-- from the code: UCP2's ladder climb fix rewrites the instruction that stores it.
local UNIT_TYPE = 0x614 + 0x8E
local AREA_RESULT = 0x614 + 0x2A8
-- setDestinationForUnit's "no route" branch: cmp eax, 1 / je / cmp eax, -1 / jne <route> /
-- mov eax, [esp+0x1C] / push eax / jmp <fail>. The hook takes the 5 bytes at +10.
local AOB_NO_ROUTE = "83 F8 01 74 ? 83 F8 FF 75 ? 8B 44 24 1C 50 E9 ? ? ? ?"
local NO_ROUTE_JNE = 8
local NO_ROUTE_SITE = 10
local NO_ROUTE_SIZE = 5
-- setDestinationForUnit's moat test: mov ecx, [esp+0x10] / push eax / call unitIsInMoat /
-- test eax, eax / je / mov dword [climbIsIllegal], 1. Smarter Walls hooks the next 7 bytes.
local AOB_MOAT_MODE = "8B 4C 24 10 50 E8 ? ? ? ? 85 C0 74 0A C7 05 ? ? ? ? 01 00 00 00"
local MOAT_MODE_OPERAND = 16

-- calculateUnitMovementSpeed, the end of the water slow-down: add word [esi+CALC], 3, then
-- the 11 bytes mov eax, [esp+0x14] / mov byte [esi+A13], 0, then test byte [eax*4+flags], 8.
local AOB_SPEED = "66 83 86 ? ? 00 00 03 8B 44 24 14 C6 86 ? ? 00 00 00 F6 04 85 ? ? ? ? 08"
local SPEED_CALC_OPERAND = 3
local SPEED_SITE = 8
local SPEED_SIZE = 11
local SPEED_A13_OPERAND = 14
local SPEED_FLAGS_OPERAND = 22

-- findPathUsingClimbingWithHeightMargin16: movsx eax, word [ecx*2+distance] /
-- cmp eax, 0x78 / mov [esp+0x14], edx / mov [esi+...], eax / jg.
local AOB_REACH = "0F BF 04 4D ? ? ? ? 83 F8 78 89 54 24 14 89 86 ? ? ? ? 0F 8F"
local REACH_SITE = 8
local REACH_SIZE = 7

-- giveTribeMoveInstruction (player and AI move orders): cmp dword [esp+0x24], 0 (the target's
-- area) / jle <drop> / mov ecx, [esp+0x48] / mov esi, [esp+0x10] / push ecx / mov ecx, esi /
-- call isTribeAllAssassins. The hook takes the 11 bytes at +0.
local AOB_MOVE_TO_WATER = "83 7C 24 24 00 0F 8E ? ? ? ? 8B 4C 24 48 8B 74 24 10 51 8B CE E8"
local MOVE_TO_WATER_JLE = 5
local MOVE_TO_WATER_SIZE = 11
-- ... its area test from the leader to the target: call calculateCanPlayerUnits... /
-- test eax, eax / jne <found> / push ebx / mov ecx, PathFindingState / call ... / test / jz.
local AOB_MOVE_ACROSS = "E8 ? ? ? ? 85 C0 75 45 53 B9 ? ? ? ? E8 ? ? ? ? 85 C0 0F 84"
local MOVE_ACROSS_SITE = 5
local MOVE_ACROSS_JNE = 2
local MOVE_ACROSS_PATHFINDER = 6
local MOVE_ACROSS_SIZE = 10
-- ... and its branch that sends every unit of the group to the tile itself
-- (applyMoveCommandOrRallyCommandToTribe, then return).
local AOB_MOVE_STRAIGHT = "8B 4C 24 58 8B 54 24 54 8B 44 24 48 51 8B 4C 24 14 52 55 57 50 E8"

-- The move cursor's click handler, after its land route test: mov edx, [mouse tile] /
-- push edx / mov ecx, UnitsState / call isTowerTileOvercrowded / test / je / xor ebx, ebx /
-- mov [esp+0x28], edi. The hook takes the 6 bytes at +0. Smarter Gatehouses patches the
-- bytes just before it.
local AOB_CURSOR = "8B 15 ? ? ? ? 52 B9 ? ? ? ? E8 ? ? ? ? 85 C0 74 ? 33 DB 89 7C 24 28"
local CURSOR_TILE_OPERAND = 2
local CURSOR_SIZE = 6
-- further down the same code, the game turns the mouse tile into x / y:
-- movsx ecx, word [eax*2 + y of tile] (+0x42, operand +0x46) / lea edx, [ecx+ecx*2] /
-- sub eax, [edx*4 + rows] (+0x4D, operand +0x50)
local CURSOR_Y_OF_TILE = 0x46
local CURSOR_ROWS = 0x50
-- ... and where its click is sent when the button goes up: cmp [draggingStopped], edi / je /
-- cmp eax, edi / mov [click started], edi / je. Only read.
local AOB_CLICK_RELEASE = "39 3D ? ? ? ? 0F 84 ? ? ? ? 3B C7 89 3D ? ? ? ? 0F 84"
local CLICK_RELEASED, CLICK_STARTED = 2, 16
local CURSOR_XY_BYTES = { [0x42] = 0x0F, [0x43] = 0xBF, [0x44] = 0x0C, [0x45] = 0x45,
  [0x4A] = 0x8D, [0x4B] = 0x14, [0x4C] = 0x49, [0x4D] = 0x2B, [0x4E] = 0x04, [0x4F] = 0x95 }
-- giveTribeMoveInstruction: mov [PathFindingState+0x98], 0 / add [tribe counter], 1 /
-- push eax / call getFirstUnitInTribeThatIsOnXTerrain / cmp ebx, eax / jne. Hook at +0x11.
local AOB_ORDER_AREA = "C7 05 ? ? ? ? 00 00 00 00 83 81 ? ? ? ? 01 50 E8 ? ? ? ? 3B D8 0F 85"
local ORDER_AREA_SITE = 0x11
local ORDER_AREA_SIZE = 6
-- giveTribeMoveInstruction reading the clicked tile: test byte [eax*4 + flags], 0x30 /
-- movsx edx, word [eax*2 + area map] ... Only read, for the area map.
local AOB_AREA_MAP = "F6 04 85 ? ? ? ? 30 0F BF 14 45 ? ? ? ? 89 44 24 3C 89 54 24 24 0F 85"
local AREA_MAP_OPERAND = 12

-- Log only: setDestinationForUnit after a route was found (cmp eax, ebx / mov [flag], ebx /
-- jle <no route> / movzx ecx, word [esi+0x6DA] / mov [esi+0x710], ax; the hook takes the
-- 7 bytes at +14) and where it gives up (mov ecx, [esp+0x14] / mov [moat mode], ebx /
-- mov [all assassins], ebx / mov [esi+0x8E6], bx / call; the hook takes the 10 bytes at +0).
local AOB_ROUTE_FOUND = "3B C3 89 1D ? ? ? ? 0F 8E ? ? ? ? 0F B7 8E DA 06 00 00 66 89 86 10 07 00 00"
local ROUTE_FOUND_SITE = 14
local ROUTE_FOUND_SIZE = 7
local UNIT_X, UNIT_Y = 0x6D8, 0x6DA
local UNIT_TILE = 0x6E8         -- the tile the unit stands on
local AOB_ROUTE_FAILED = "8B 4C 24 14 89 1D ? ? ? ? 89 1D ? ? ? ? 66 89 9E E6 08 00 00 E8"
local ROUTE_FAILED_SIZE = 10

-- setDestinationForUnit after a land connection through a gatehouse or ladder was found:
-- je <no route> / mov edx, [esp+0x20] / movsx ecx, ax / mov eax, [esp+0x1C] / push x3 /
-- mov ecx, PathFindingState. The hook takes the 7 bytes at +2 (UCP2's ladder climb fix
-- patches the 10 bytes before it).
local AOB_CLIMB_ROUTE = "74 45 8B 54 24 20 0F BF C8 8B 44 24 1C 51 52 50 B9"
local CLIMB_ROUTE_SITE = 2
local CLIMB_ROUTE_SIZE = 7
-- findPathUsingClimbingWithHeightMargin16, the moat route search (its start).
local AOB_MOAT_SEARCH = "83 EC 08 55 8B 6C 24 10 81 FD 8F 01 00 00 56 57 8B F1"
-- ... its step without a path link (test ebp, 0x100 / jne <next direction>, 12 bytes; ebp = the
-- tile's flags, edi = the next tile, ebx = the direction, [esp+0x10] / [esp+0x14] = x / y):
-- +0x12 reads the next tile's flags, +0xF8 / +0x11F the direction's x / y step.
local AOB_MOAT_STEP = "F7 C5 00 01 00 00 0F 85 ? ? ? ? F7 C5 00 00 00 40 8B 04 BD ? ? ? ? 74 ? A9 00 08 00 40 75 ? A9 B1 15 50 4A"
local MOAT_STEP_SIZE = 12
local MOAT_STEP_FLAGS, MOAT_STEP_DX, MOAT_STEP_DY = 0x12 + 3, 0xF8 + 4, 0x11F + 4
local CORNER_BLOCKERS = 0x0A5015B1   -- what the game keeps a unit stepping out of the moat from
local PROBE_TILES = 100000     -- tiles each test search looks at, at most (the game's own limit)
local CURSOR_TICKS = 10        -- a cursor answer is searched again after this many game ticks
-- setDestinationForUnit: mov eax, [esp+0x20] / cmp eax, edx / je <same area> / cmp [climbIsIllegal]
local AOB_SAME_AREA = "8B 44 24 20 3B C2 0F 84 ? ? ? ? 39 1D ? ? ? ? 0F 84"
local SAME_AREA_SIZE = 12
-- doPathfinding where it picks its search: cmp [esi+0x80], edi / mov [esi+0x1BB3C], edi /
-- push edi / je. +0x44 calls findLinkageBasedPathOrWalkRadius, the path link search player
-- soldiers' routes come from (gates, no moat); +0xC5 is cmp eax, edi / je <fail> right after
-- the searches, where the route is traced.
local AOB_SEARCH_PICK = "39 BE 80 00 00 00 89 BE 3C BB 01 00 57 74"
local SEARCH_PICK_SIZE = 13
local SEARCH_PICK_LINK_CALL = 0x44
local SEARCH_PICK_AFTER = 0xC5
local AFTER_SEARCH_BYTES = { 0x3B, 0xC7, 0x0F, 0x84 }
local MOAT_SEARCH_ROWS = { 0xE6, { 0x8D, 0x04, 0x7F, 0x8B, 0x14, 0x85 } }   -- operand at +6
-- its step count per tile (ALG_PathFindingDistanceTileMap): mov word [eax*2 + map], dx
local MOAT_SEARCH_STEPS = { 0x100, { 0x66, 0x89, 0x14, 0x45 } }             -- operand at +4
-- and its generation per tile (ALG_PathFindingFlagTileMap): mov word [eax*2 + map], dx
local MOAT_SEARCH_VISITED = { 0x112 }                                       -- operand at +4
-- its direction bits and the path links per tile (operands), where it reaches a new tile
-- (movzx edx, word [esi+0x1BB14]) and where it goes on to the next queued tile.
local MOAT_SEARCH_MASKS, MOAT_SEARCH_LINKS = 0x1F3, 0x1F9
local MOAT_SEARCH_REACHED, REACHED_SIZE = 0x2E8, 7
local MOAT_SEARCH_ADVANCE = 0x384
local MOAT_SEARCH_PARTS = {
  { 0x1F1, { 0x8A, 0x83 } }, { 0x1F7, { 0x84, 0x81 } },
  { 0x2E8, { 0x0F, 0xB7, 0x96, 0x14, 0xBB, 0x01, 0x00 } },
  { 0x384, { 0x83, 0x86, 0x18, 0xBB, 0x01, 0x00, 0x01 } },
}
-- The route tracer where it takes a neighbour tile (10 bytes at +0).
local AOB_TRACE_STEP = "89 54 24 28 89 7C 24 24 8B D9 BF 01 00 00 00 03 CF 83 F9 08"
local TRACE_STEP_SIZE = 10
local USUAL_SPEED = 4          -- delay per step assumed for a unit that already stands in a moat
local CANNOT_CLIMB = 0x984     -- set when the unit's route is a moat route
-- despawnUnreachableUnit: mov edx, [esp+4] / mov eax, edx / imul eax, eax, 0x490 /
-- cmp word [eax+ecx+0x8B8], 0 / push esi / lea esi, [eax+ecx]
local AOB_DESPAWN = "8B 54 24 04 8B C2 69 C0 90 04 00 00 66 83 BC 08 B8 08 00 00 00 56 8D 34 08"
local DESPAWN_SIZE = 6
local OWN_SPEED = 0x960        -- the unit's own delay per step (calculated: 0x95E)

-- Log only: giveTribeMoveInstructionHumans, the player's move orders (its first 8 bytes).
local AOB_HUMAN_ORDER = "8B 54 24 04 8B 4C 24 14 8B C2 69 C0 ? ? 00 00 84 C9"
local HUMAN_ORDER_SIZE = 8

-- recomputeAttackInfo, the wall list's area test: movsx eax, word [edi*2+areas] /
-- mov ecx, [startArea] / mov edx, [esp+0x30] / push 0, eax, ecx, edx /
-- mov ecx, PathFindingState / call calculateCanPlayerUnitsNavigateToAreaFromArea / ...
-- UCP2's ai_attackwave option patches from +0x35 on, so the pattern ends before it.
local AOB_WALL_AREA = "0F BF 04 7D ? ? ? ? 8B 0D ? ? ? ? 8B 54 24 30 6A 00 50 51 52 B9 ? ? ? ? E8 ? ? ? ? 85 C0 74 ? 81 BE ? ? ? ? E8 03 00 00"
local WALL_AREA_PATHFINDER = 0x18
local WALL_AREA_CALL = 0x1C
-- ... and a little later where it takes the neighbour tile: test eax, eax / jne /
-- mov eax, [someY] / lea ecx, [edi+eax*8] / mov eax, [ecx*4+directions] / add eax, ebp.
local AOB_WALL_NEIGHBOUR = "85 C0 0F 85 ? ? ? ? A1 ? ? ? ? 8D 0C C7 8B 04 8D ? ? ? ? 03 C5"
local WALL_NEIGHBOUR_SOME_Y = 9
local WALL_NEIGHBOUR_DIRS = 19
-- canNavigateFunctionReturnsArea(player, area, x, y): floods moat water from (x, y).
local AOB_MOAT_FLOOD = "83 EC 08 53 8B 5C 24 18 33 C0 81 FB 8F 01 00 00 56 8B F1 57 89 46 4C 89 46 48 89 46 44"
-- findEnemyWalls' loop: cmp dword [edi+4], 9999 / jge / cmp dword [edi+8], 0 / jne /
-- mov eax, [edi] / movsx esi, word [eax*2+yOfTile] / movsx edx, word [ebx+unitY] /
-- lea ecx, [esi+esi*2] / sub eax, [ecx*4+rowStart]. The hook takes 10 bytes at +0xF; an
-- entry is passed over at +0x73 (mov eax, [esp+0x18], as after a farther entry).
local AOB_WALL_PICK = "81 7F 04 0F 27 00 00 7D ? 83 7F 08 00 75 ? 8B 07 0F BF 34 45 ? ? ? ? 0F BF 93 ? ? ? ? 8D 0C 76 2B 04 8D ? ? ? ?"
local WALL_PICK_SITE = 0x0F
local WALL_PICK_SIZE = 10
local WALL_PICK_Y_OF_TILE = 0x15
local WALL_PICK_UNIT_Y = 0x1C
local WALL_PICK_ROW_START = 0x26
local WALL_PICK_NEXT = { 0x73, { 0x8B, 0x44, 0x24, 0x18 } }
local UNIT_Y_TO_TYPE = 0x6DA - 0x6A2
-- assignAttackTargetsForTribe: call setDestinationForUnit / test eax, eax / jne +9 /
-- mov word [edi+logicalState], 3 (9 bytes at +9).
local AOB_WALL_FAIL = "E8 ? ? ? ? 85 C0 75 09 66 C7 87 ? ? ? ? 03 00 0F BF 87"
local WALL_FAIL_SITE = 9
local WALL_FAIL_SIZE = 9
local WALL_FAIL_STATE = 12
-- The game tick counter: mov ecx, [edi+0x998] / mov edx, [ticks] in updateUnits.
local AOB_TICKS = "8B 8F 98 09 00 00 8B 15 ? ? ? ?"
local TICKS_OPERAND = 8

---------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------

local function scan(pattern, purpose)
  local found, address = pcall(core.AOBScan, pattern)
  if not found or not address then error(purpose .. " not found", 0) end
  return address
end

local function scan_from(pattern, start, purpose)
  local found, address = pcall(core.AOBScan, pattern, start, start + 0x100)
  if not found or not address then error(purpose .. " not found", 0) end
  return address
end

local function expectByte(address, byte, purpose)
  if (core.readByte(address) & 0xFF) ~= byte then
    error(string.format("%s: %s at 0x%X is not the code this module knows", MODULE_NAME,
      purpose, address), 0)
  end
end

local function shortTarget(address)
  local offset = core.readByte(address + 1) & 0xFF
  if offset >= 0x80 then offset = offset - 0x100 end
  return address + 2 + offset
end

-- FASM gets a fixed 64 KB for source, symbols and output: only pass what a script uses.
local function assemble(script, values)
  local used = {}
  for name, value in pairs(values) do
    if script:find("%f[%w_]" .. name .. "%f[^%w_]") then
      used[name] = value
    end
  end
  return core.allocateAssembly(script, used)
end

-- Code writes wait in `patches` until every site of their feature is found (see enable).
local patches = {}

local function jumpTo(address, target, size)
  local code = { 0xE9, core.itob(core.getRelativeAddress(address, target, -5)) }
  for _ = 6, size do
    code[#code + 1] = 0x90
  end
  patches[#patches + 1] = { address, code }
end

-- Runs one optional feature; when one of its sites is missing, its patches are dropped.
local function optional(name, install)
  local mark = #patches
  local ok, problem = pcall(install)
  if ok then return end
  for index = #patches, mark + 1, -1 do patches[index] = nil end
  log(ERROR, "Moat Wading: " .. name .. " is off: " .. tostring(problem))
end

-- A cdecl function with no arguments that runs `callback` in lua (only for the log).
local function luaFunction(callback)
  local pad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  local reported = false
  core.detourCode(function(registers)
    local ok, message = pcall(callback)
    if not ok and not reported then
      reported = true
      log(WARNING, "Moat Wading: the order log failed: " .. tostring(message))
    end
    return registers
  end, pad, 5)
  return pad
end

-- The "log moat orders" lines: one per step a moat order passes, at most 200 in 10 seconds.
local function orderLog(logData, unitsState, maps)
  local lines, windowStart = 0, os.clock()
  local lastCursorLine = -1
  local function unit(pointer)
    local index = math.floor((pointer - unitsState) / 0x490)
    return string.format("unit %d (type %d) at %d,%d", index,
      core.readSmallInteger(pointer + UNIT_TYPE), core.readSmallInteger(pointer + UNIT_X),
      core.readSmallInteger(pointer + UNIT_Y))
  end
  local function leader(index)
    return unit(unitsState + index * 0x490)
  end
  return function()
    local kind = core.readInteger(logData)
    if kind == 9 then
      if os.clock() - lastCursorLine < 0.25 then return end
      lastCursorLine = os.clock()
    else
      if os.clock() - windowStart > 10 then lines, windowStart = 0, os.clock() end
      lines = lines + 1
      if lines > 200 then return end
    end
    local a, b, c = core.readInteger(logData + 4), core.readInteger(logData + 8), core.readInteger(logData + 12)
    local text
    if kind == 1 then
      text = string.format("move order into the moat at %d,%d: group led by %s goes straight there", b, c, leader(a))
    elseif kind == 2 then
      text = string.format("move order to %d,%d (no land route): group led by %s goes straight there", b, c, leader(a))
    elseif kind == 6 then
      text = string.format("move order to %d,%d (no land route): group led by %s, which cannot wade, goes to the nearest spot", b, c, leader(a))
    elseif kind == 3 then
      text = string.format("%s -> %d,%d: no land route, searching a moat route", unit(a), b, c)
    elseif kind == 4 then
      text = string.format("%s: moat route found, %d steps", unit(a), b)
    elseif kind == 5 then
      text = string.format("%s: no moat route found either, the unit stays", unit(a))
    elseif kind == 13 then
      text = string.format("%s -> %d,%d: same area, the way round through a gate is much longer, taking the moat route (reuse flag was %d)",
        unit(a), b, c, core.readInteger(logData + 16))
    elseif kind == 12 then
      local wade, land = core.readInteger(logData + 16), core.readInteger(logData + 20)
      text = string.format("route test to %d,%d: wading takes %s, way round %s -> %s", a, b,
        wade > 0 and tostring(wade) or "not found",
        land > 0 and (land .. " steps") or "not found", c ~= 0 and "wade" or "go round")
    elseif kind == 11 then
      text = string.format("move order to %d,%d: the way round through a gate is much longer, group led by %s goes straight there", b, c, leader(a))
    elseif kind == 10 then
      text = string.format("%s -> %d,%d: the way round through a gate or ladder is much longer, taking the moat route", unit(a), b, c)
    elseif kind == 8 then
      text = string.format("player move order: group %d to %d,%d", a, b, c)
    elseif kind == 9 then
      local what = "outside the map"
      if maps.flags and b >= 0 and b < TILES then
        local water = core.readInteger(maps.flags + b * 4) & 0x40000000 ~= 0
        what = water and "moat water" or string.format("ground of area %d", core.readSmallInteger(maps.area + b * 2))
      end
      local before = core.readInteger(logData + 16)
      local first = a > 0 and leader(a) or "no soldier"
      text = string.format("cursor over tile %d (%s), first selected %s: land route %s, cursor says %s",
        b, what, first, before ~= 0 and "yes" or "no", c ~= 0 and "go" or "can't go")
    else
      text = "unknown entry " .. tostring(kind)
    end
    log(INFO, "Moat Wading: " .. text)
  end
end

local function setting(config, name)
  if type(config) == "table" and config[name] ~= nil then
    if type(config[name]) == "boolean" then return config[name] end
    log(ERROR, "Moat Wading: " .. name .. " must be on or off. Using the default.")
  end
  return DEFAULTS[name]
end

local function number(config, name, low, high)
  if type(config) ~= "table" then return DEFAULTS[name] end
  local value = config[name]
  if value == nil then return DEFAULTS[name] end
  if type(value) ~= "number" then
    log(ERROR, "Moat Wading: " .. name .. " must be a number. Using the default.")
  elseif value >= low and value <= high and value % 1 == 0 then
    return value
  else
    log(WARNING, "Moat Wading: " .. name .. " is outside the allowed values. Using the default.")
  end
  return DEFAULTS[name]
end

---------------------------------------------------------------------------------------
-- Enable
---------------------------------------------------------------------------------------

local function enable(self, config)
  if not setting(config, "enabled") then
    log(INFO, "Moat Wading is off.")
    return
  end
  local percent = number(config, "wadeSpeed", 10, 100)
  local heavyPercent = number(config, "heavyWadeSpeed", 10, 100)
  local detour = number(config, "detour", 0, 1000)

  local ok, problem = pcall(function()
    local moatMode = core.readInteger(scan(AOB_MOAT_MODE, "setDestinationForUnit's moat test") + MOAT_MODE_OPERAND)

    local noRoute = scan(AOB_NO_ROUTE, "setDestinationForUnit's no-route branch")
    local site = noRoute + NO_ROUTE_SITE
    expectByte(noRoute + NO_ROUTE_JNE, 0x75, "setDestinationForUnit's route jump")
    local route = shortTarget(noRoute + NO_ROUTE_JNE)

    local speed = scan(AOB_SPEED, "calculateUnitMovementSpeed")
    local reach = scan(AOB_REACH, "the moat route search") + REACH_SITE

    local waders = core.allocate(TYPE_COUNT, true)
    for _, kind in ipairs(WADER_TYPES) do
      core.writeByte(waders + kind, 1)
    end
    for _, kind in ipairs(HEAVY_TYPES) do
      core.writeByte(waders + kind, 2)
    end

    local unitTypeAt = core.readInteger(scan(AOB_WALL_PICK, "findEnemyWalls") + WALL_PICK_UNIT_Y) - UNIT_Y_TO_TYPE
    local debug = setting(config, "logOrders")
    local logData = core.allocate(24, true)
    local pending = core.allocate(4, true)
    local lastTile = core.allocate(4, true)
    core.writeInteger(lastTile, -1)
    local maps = {}
    local pad = debug and luaFunction(orderLog(logData, unitTypeAt - UNIT_TYPE, maps)) or 0
    local logValues = { DEBUG = debug and 1 or 0, LOG = logData, PAD = pad, PENDING = pending }
    local function with(values)
      for name, value in pairs(logValues) do values[name] = value end
      return values
    end

    local force = core.allocate(4, true)
    local routeCost = core.allocate(4, true)
    local costOf = assemble(templates.costOf, {
      PERCENT = percent, HEAVY_PERCENT = heavyPercent, UNIT_TYPE = UNIT_TYPE, WADERS = waders,
      OWN_SPEED = OWN_SPEED, MARSH_DELAY = MARSH_DELAY,
    })
    jumpTo(site, assemble(templates.wade, with({
      AREA_RESULT = AREA_RESULT, FORCE = force, COST_OF = costOf,
      UNIT_TYPE = UNIT_TYPE,
      TYPE_COUNT = TYPE_COUNT,
      WADERS = waders,
      MOAT_MODE = moatMode,
      ROUTE = route,
      RESUME = site + NO_ROUTE_SIZE,
    })), NO_ROUTE_SIZE)

    if debug then
      local found = scan(AOB_ROUTE_FOUND, "setDestinationForUnit's found route") + ROUTE_FOUND_SITE
      jumpTo(found, assemble(templates.routeFound, {
        MOAT_MODE = moatMode, PENDING = pending, LOG = logData, PAD = pad,
        UNIT_Y = UNIT_Y, RESUME = found + ROUTE_FOUND_SIZE,
      }), ROUTE_FOUND_SIZE)
      local failed = scan(AOB_ROUTE_FAILED, "setDestinationForUnit's failed route")
      if core.readInteger(failed + 6) ~= moatMode then
        error("setDestinationForUnit's failed route does not clear the moat mode flag")
      end
      jumpTo(failed, assemble(templates.routeFailed, {
        MOAT_MODE = moatMode, PENDING = pending, LOG = logData, PAD = pad,
        RESUME = failed + ROUTE_FAILED_SIZE,
      }), ROUTE_FAILED_SIZE)
      log(INFO, "Moat Wading: logging moat orders to this log.")
    end

    -- Move orders: a group led by a foot soldier goes straight for a tile across or in a moat.
    local flags = core.readInteger(speed + SPEED_FLAGS_OPERAND)
    local straight = scan(AOB_MOVE_STRAIGHT, "giveTribeMoveInstruction's straight move")
    local water = scan(AOB_MOVE_TO_WATER, "giveTribeMoveInstruction's target test")
    expectByte(water + MOVE_TO_WATER_JLE, 0x0F, "giveTribeMoveInstruction's target test")
    jumpTo(water, assemble(templates.moveToWater, with({
      TILES = TILES,
      TILE_FLAGS = flags,
      UNIT_TYPE_AT = unitTypeAt,
      TYPE_COUNT = TYPE_COUNT,
      WADERS = waders,
      STRAIGHT = straight,
      DROP = (water + MOVE_TO_WATER_JLE + 6 + core.readInteger(water + MOVE_TO_WATER_JLE + 2)) & 0xFFFFFFFF,
      RESUME = water + MOVE_TO_WATER_SIZE,
    })), MOVE_TO_WATER_SIZE)
    local across = scan(AOB_MOVE_ACROSS, "giveTribeMoveInstruction's area test") + MOVE_ACROSS_SITE
    expectByte(across + MOVE_ACROSS_JNE, 0x75, "giveTribeMoveInstruction's area test")
    local pathfinder = core.readInteger(across + MOVE_ACROSS_PATHFINDER)
    local moatSearch = scan(AOB_MOAT_SEARCH, "the moat route search")
    -- no diagonal moat step between two walls (or any tiles a unit cannot leave the moat to)
    local step = scan(AOB_MOAT_STEP, "the moat route search's step test")
    expectByte(step + 6, 0x0F, "the moat route search's step test")
    expectByte(step + MOAT_STEP_DX - 4, 0x0F, "the moat route search's direction table")
    expectByte(step + MOAT_STEP_DY - 4, 0x0F, "the moat route search's direction table")
    local refuse = (step + 12 + core.readInteger(step + 8)) & 0xFFFFFFFF  -- read before the hook goes in
    jumpTo(step, assemble(templates.moatCorner, {
      FLAGS = core.readInteger(step + MOAT_STEP_FLAGS),
      DIR_X = core.readInteger(step + MOAT_STEP_DX), DIR_Y = core.readInteger(step + MOAT_STEP_DY),
      ROWS = core.readInteger(moatSearch + MOAT_SEARCH_ROWS[1] + 6),
      BLOCKERS = CORNER_BLOCKERS,
      REJECT = refuse,
      RESUME = step + MOAT_STEP_SIZE,
    }), MOAT_STEP_SIZE)
    for index, byte in ipairs(MOAT_SEARCH_ROWS[2]) do
      expectByte(moatSearch + MOAT_SEARCH_ROWS[1] + index - 1, byte, "the moat route search's row table")
    end
    for index, byte in ipairs(MOAT_SEARCH_STEPS[2]) do
      expectByte(moatSearch + MOAT_SEARCH_STEPS[1] + index - 1, byte, "the moat route search's step map")
    end
    local pick = scan(AOB_SEARCH_PICK, "doPathfinding's search choice")
    expectByte(pick + SEARCH_PICK_LINK_CALL, 0xE8, "doPathfinding's path link search call")
    for index, byte in ipairs(AFTER_SEARCH_BYTES) do
      expectByte(pick + SEARCH_PICK_AFTER + index - 1, byte, "doPathfinding after its searches")
    end
    local cursor = scan(AOB_CURSOR, "the troops' move cursor")
    local release = scan(AOB_CLICK_RELEASE, "the move cursor's click")
    for offset, byte in pairs(CURSOR_XY_BYTES) do
      expectByte(cursor + offset, byte, "the move cursor's tile to x / y")
    end
    for _, part in ipairs(MOAT_SEARCH_PARTS) do
      for index, byte in ipairs(part[2]) do
        expectByte(moatSearch + part[1] + index - 1, byte, "the moat route search")
      end
    end
    expectByte(moatSearch + MOAT_SEARCH_VISITED[1], 0x66, "the moat route search's generation map")
    expectByte(moatSearch + MOAT_SEARCH_VISITED[1] + 1, 0x89, "the moat route search's generation map")
    local function cell() return core.allocate(4, true) end
    local cost, limit, stage = cell(), cell(), cell()
    core.writeInteger(cost, 1)
    core.writeInteger(limit, REACH)
    local ticks = core.readInteger(scan(AOB_TICKS, "the game tick counter") + TICKS_OPERAND)
    local rounds, weighted, waterTick, cacheTile = core.allocate(TILES * 4, true), cell(), cell(), cell()
    local requeues, requeueLimit = cell(), cell()
    local newWeighted = assemble(templates.newWeighted, {
      ROUNDS = rounds, WEIGHTED = weighted, REQUEUES = requeues, REQUEUE_LIMIT = requeueLimit, TILES = TILES,
    })
    -- Every map or save load starts these afresh (Map Extensions calls these functions).
    local resets = { function()
      core.setMemory(rounds, 0, TILES * 4)
      core.writeInteger(weighted, 0)
      core.writeInteger(waterTick, -1)
      core.writeInteger(cacheTile, -1)
    end }
    resets[1]()
    local parent = core.allocate(TILES * 4, true)
    local rows = core.readInteger(moatSearch + MOAT_SEARCH_ROWS[1] + 6)
    local distances = core.readInteger(moatSearch + MOAT_SEARCH_STEPS[1] + 4)
    local visited = core.readInteger(moatSearch + MOAT_SEARCH_VISITED[1] + 4)
    local masks = core.readInteger(moatSearch + MOAT_SEARCH_MASKS)
    local links = core.readInteger(moatSearch + MOAT_SEARCH_LINKS)
    jumpTo(reach, assemble(templates.reach, {
      STAGE = stage, COST = cost, LIMIT = limit, TILE_FLAGS = flags, TILES = TILES,
      ROUNDS = rounds, WEIGHTED = weighted, REQUEUES = requeues, REQUEUE_LIMIT = requeueLimit,
      DISTANCES = distances,
      ADVANCE = moatSearch + MOAT_SEARCH_ADVANCE, RESUME = reach + REACH_SIZE,
    }), REACH_SIZE)
    jumpTo(moatSearch + MOAT_SEARCH_REACHED, assemble(templates.reached, {
      STAGE = stage, COST = cost, TILE_FLAGS = flags, MASKS = masks, LINKS = links, PARENT = parent,
      REJECT = refuse,
      RESUME = moatSearch + MOAT_SEARCH_REACHED + REACHED_SIZE,
    }), REACHED_SIZE)
    local probe = assemble(templates.probe, with({
      TILE_FLAGS = flags, TILES = TILES, ROWS = rows, DISTANCES = distances, PARENT = parent,
      DIR_X = core.readInteger(step + MOAT_STEP_DX), DIR_Y = core.readInteger(step + MOAT_STEP_DY),
      MASKS = masks, LINKS = links, COST = cost, LIMIT = limit, PCOST = routeCost,
      COST_OF = costOf, START = cell(), TARGET = cell(), RESULT = cell(),
      WADE_STEPS = cell(), LAND_STEPS = cell(),
      PROBE_TILES = PROBE_TILES, PATHFINDER = pathfinder, MOAT_SEARCH = moatSearch,
      REACH = REACH, DETOUR = detour, NEW_WEIGHTED = newWeighted,
      REQUEUES = requeues, REQUEUE_LIMIT = requeueLimit, BUDGET = PROBE_TILES,
      TICKS = ticks, WATER_TICK = waterTick, WATER_SEEN = cell(),
    }))
    jumpTo(across, assemble(templates.moveAcross, with({
      UNITS = unitTypeAt - UNIT_TYPE,
      UNIT_X_AT = unitTypeAt - UNIT_TYPE + UNIT_X, UNIT_Y_AT = unitTypeAt - UNIT_TYPE + UNIT_Y,
      PROBE = probe,
      FOUND = shortTarget(across + MOVE_ACROSS_JNE),
      UNIT_TYPE_AT = unitTypeAt,
      TYPE_COUNT = TYPE_COUNT,
      WADERS = waders,
      STRAIGHT = straight,
      PATHFINDER = pathfinder,
      RESUME = across + MOVE_ACROSS_SIZE,
    })), MOVE_ACROSS_SIZE)
    local areaMap = core.readInteger(scan(AOB_AREA_MAP, "the area map") + AREA_MAP_OPERAND)
    maps.flags, maps.area = flags, areaMap
    jumpTo(cursor, assemble(templates.cursor, with({
      LOG_BEFORE = logData + 16, LAST_TILE = lastTile,
      UNIT_TYPE_AT = unitTypeAt,
      TYPE_COUNT = TYPE_COUNT,
      WADERS = waders,
      MOUSE_TILE = core.readInteger(cursor + CURSOR_TILE_OPERAND),
      TILES = TILES,
      TILE_FLAGS = flags,
      AREA_MAP = areaMap,
      UNIT_TILE_AT = unitTypeAt - UNIT_TYPE + UNIT_TILE,
      UNIT_X_AT = unitTypeAt - UNIT_TYPE + UNIT_X, UNIT_Y_AT = unitTypeAt - UNIT_TYPE + UNIT_Y,
      CACHE_TILE = cacheTile, CACHE_UNIT = core.allocate(4, true),
      CACHE_FROM = core.allocate(4, true), CACHE_RESULT = core.allocate(4, true),
      CACHE_TICK = cell(), TICKS = ticks, CURSOR_TICKS = CURSOR_TICKS,
      RELEASED = core.readInteger(release + CLICK_RELEASED), CLICK_STARTED = core.readInteger(release + CLICK_STARTED),
      CURSOR_TILES = PROBE_TILES, PATHFINDER = pathfinder, MOAT_SEARCH = moatSearch,
      Y_OF_TILE = core.readInteger(cursor + CURSOR_Y_OF_TILE),
      ROWS = core.readInteger(cursor + CURSOR_ROWS),
      RESUME = cursor + CURSOR_SIZE,
    })), CURSOR_SIZE)
    jumpTo(pick, assemble(templates.searchPick, {
      FORCE = force, MOAT_SEARCH = moatSearch, COST = cost, NEW_WEIGHTED = newWeighted,
      USUAL_COST = math.max(1, (USUAL_SPEED + MARSH_DELAY) * 100 // (percent * USUAL_SPEED)),
      ROWS = rows, DISTANCES = distances, VISITED = visited, PARENT = parent,
      AFTER = pick + SEARCH_PICK_AFTER, RESUME = pick + SEARCH_PICK_SIZE,
    }), SEARCH_PICK_SIZE)
    local trace = scan(AOB_TRACE_STEP, "the route tracer")
    jumpTo(trace, assemble(templates.traceStep, { RESUME = trace + TRACE_STEP_SIZE }), TRACE_STEP_SIZE)
    local order = scan(AOB_ORDER_AREA, "giveTribeMoveInstruction's area test") + ORDER_AREA_SITE
    jumpTo(order, assemble(templates.orderArea, with({
      UNIT_TYPE_AT = unitTypeAt, TYPE_COUNT = TYPE_COUNT, WADERS = waders, PROBE = probe,
      STRAIGHT = straight, UNITS = unitTypeAt - UNIT_TYPE,
      FIRST_UNIT = order + 6 + core.readInteger(order + 2),
      RESUME = order + ORDER_AREA_SIZE,
    })), ORDER_AREA_SIZE)
    local despawn = scan(AOB_DESPAWN, "despawnUnreachableUnit")
    jumpTo(despawn, assemble(templates.keepWader, {
      CANNOT_CLIMB = CANNOT_CLIMB, UNIT_TYPE = UNIT_TYPE, TYPE_COUNT = TYPE_COUNT,
      WADERS = waders, RESUME = despawn + DESPAWN_SIZE,
    }), DESPAWN_SIZE)
    local same = scan(AOB_SAME_AREA, "setDestinationForUnit's same area test")
    jumpTo(same, assemble(templates.sameArea, with({
      UNIT_TYPE = UNIT_TYPE, TYPE_COUNT = TYPE_COUNT, WADERS = waders,
      UNIT_X = UNIT_X, UNIT_Y = UNIT_Y, PROBE = probe, FORCE = force, PCOST = routeCost,
      MOAT_MODE = moatMode,
      SAME = same + 12 + core.readInteger(same + 8),
      RESUME = same + SAME_AREA_SIZE,
    })), SAME_AREA_SIZE)

    local climb = scan(AOB_CLIMB_ROUTE, "setDestinationForUnit's gate / ladder route") + CLIMB_ROUTE_SITE
    jumpTo(climb, assemble(templates.preferWading, with({
      UNIT_TYPE = UNIT_TYPE, TYPE_COUNT = TYPE_COUNT, WADERS = waders,
      UNIT_X = UNIT_X, UNIT_Y = UNIT_Y, PROBE = probe, FORCE = force, PCOST = routeCost,
      MOAT_MODE = moatMode, ROUTE = route,
      RESUME = climb + CLIMB_ROUTE_SIZE,
    })), CLIMB_ROUTE_SIZE)

    if debug then
      local human = scan(AOB_HUMAN_ORDER, "giveTribeMoveInstructionHumans")
      jumpTo(human, assemble(templates.humanOrder, {
        LOG = logData, PAD = pad, RESUME = human + HUMAN_ORDER_SIZE,
      }), HUMAN_ORDER_SIZE)
    end

    if setting(config, "aiWalls") then optional("AI walls through moats", function()
      local area = scan(AOB_WALL_AREA, "the AI wall list's area test")
      local call = area + WALL_AREA_CALL
      expectByte(call, 0xE8, "the AI wall list's area test")
      local neighbour = scan_from(AOB_WALL_NEIGHBOUR, area, "the AI wall list's neighbour tile")
      local pick = scan(AOB_WALL_PICK, "findEnemyWalls")
      local nextEntry = pick + WALL_PICK_NEXT[1]
      for index, byte in ipairs(WALL_PICK_NEXT[2]) do
        expectByte(nextEntry + index - 1, byte, "findEnemyWalls' next entry")
      end
      local fail = scan(AOB_WALL_FAIL, "assignAttackTargetsForTribe's failed order")
      local yOfTile = core.readInteger(pick + WALL_PICK_Y_OF_TILE)
      local rowStart = core.readInteger(pick + WALL_PICK_ROW_START)
      local blocked = core.allocate(TILES * 4, true)
      local state = core.allocate(16, true)
      local stamps = core.allocate(TILES * 4, true)

      local wrapper = assemble(templates.wallReach, {
        ORIGINAL = (call + 5 + core.readInteger(call + 1)) & 0xFFFFFFFF,
        SOME_Y = core.readInteger(neighbour + WALL_NEIGHBOUR_SOME_Y),
        DIRS = core.readInteger(neighbour + WALL_NEIGHBOUR_DIRS),
        TILES = TILES,
        TILE_FLAGS = flags,
        TICKS = ticks,
        LAST_TICK = state,
        LAST_PLAYER = state + 4,
        LAST_START = state + 8,
        PASS = state + 12,
        STAMPS = stamps,
        PATHFINDER = core.readInteger(area + WALL_AREA_PATHFINDER),
        Y_OF_TILE = yOfTile,
        ROW_START = rowStart,
        MOAT_FLOOD = scan(AOB_MOAT_FLOOD, "canNavigateFunctionReturnsArea"),
      })
      local pickCode = assemble(templates.wallPick, {
        TILES = TILES,
        TILE_FLAGS = flags,
        UNIT_TYPE_AT = core.readInteger(pick + WALL_PICK_UNIT_Y) - UNIT_Y_TO_TYPE,
        TYPE_COUNT = TYPE_COUNT,
        WADERS = waders,
        BLOCKED = blocked,
        TICKS = ticks,
        HOLD = HOLD_TICKS,
        Y_OF_TILE = yOfTile,
        RESUME = pick + WALL_PICK_SITE + WALL_PICK_SIZE,
        NEXT_ENTRY = nextEntry,
      })
      local failCode = assemble(templates.wallFail, {
        ROW_START = rowStart,
        TILES = TILES,
        TILE_FLAGS = flags,
        TICKS = ticks,
        BLOCKED = blocked,
        LOGICAL_STATE = core.readInteger(fail + WALL_FAIL_STATE),
        RESUME = fail + WALL_FAIL_SITE + WALL_FAIL_SIZE,
      })
      patches[#patches + 1] = { call, { 0xE8, core.itob(core.getRelativeAddress(call, wrapper, -5)) } }
      jumpTo(pick + WALL_PICK_SITE, pickCode, WALL_PICK_SIZE)
      jumpTo(fail + WALL_FAIL_SITE, failCode, WALL_FAIL_SIZE)
      -- Moat spots on hold and the moat flood's answers belong to one game.
      resets[#resets + 1] = function()
        core.setMemory(blocked, 0, TILES * 4)
        core.setMemory(stamps, 0, TILES * 4)
        core.setMemory(state, 0, 16)
      end
      log(INFO, "Moat Wading: AI foot soldiers attack walls through moats.")
    end) end

    local fill = 0
    if setting(config, "fillMoats") then optional("filling enemy moats", function()
      local diggers = core.allocate(TYPE_COUNT, true)
      for _, kind in ipairs(DIGGER_TYPES) do core.writeByte(diggers + kind, 1) end
      local search = scan(AOB_FILL_SEARCH, "findNearestFriendlyMoatTileForDigging")
      for _, part in ipairs({ FILL_SEARCH_ENTRIES, FILL_SEARCH_TEAMS }) do
        for index, byte in ipairs(part[2]) do
          expectByte(search + part[1] + index - 1, byte, "findNearestFriendlyMoatTileForDigging")
        end
      end
      local diggable = scan(AOB_DIGGABLE, "findNearestDiggableMoatPoint")
      expectByte(diggable + DIGGABLE_TILE_MAP[1], DIGGABLE_TILE_MAP[2][1], "findNearestDiggableMoatPoint")
      local fillValues = {
        DIGGERS = diggers, TYPE_COUNT = TYPE_COUNT, UNIT_TYPE = UNIT_TYPE, UNIT_OWNER = UNIT_OWNER,
        TILE_MAP = core.readInteger(diggable + DIGGABLE_TILE_MAP[1] + 1),
        OWNED_MOAT = scan(AOB_OWNED_MOAT, "returnOwnedMoatAtTile"),
        MOAT_ENTRIES = core.readInteger(search + FILL_SEARCH_ENTRIES[1] + 2),
        TEAMS = core.readInteger(search + FILL_SEARCH_TEAMS[1] + 3),
        Y_OF_TILE = core.readInteger(cursor + CURSOR_Y_OF_TILE),
        ROWS = core.readInteger(moatSearch + MOAT_SEARCH_ROWS[1] + 6),
        ORDER_FILL = ORDER_FILL,
      }
      for name, offset in pairs(FILL_FIELDS) do fillValues[name] = offset end
      fill = assemble(templates.fill, fillValues)
      log(INFO, "Moat Wading: diggers fill enemy moats instead of wading.")
    end) end

    do
      jumpTo(speed + SPEED_SITE, assemble(templates.speed, {
        FILL_ON = fill ~= 0 and 1 or 0, FILL = fill,
        TILES = TILES,
        NEXT_TILE = NEXT_TILE,
        MARSH_DELAY = MARSH_DELAY,
        HEAVY_PERCENT = heavyPercent,
        FLAG_A13 = core.readInteger(speed + SPEED_A13_OPERAND),
        TILE_FLAGS = core.readInteger(speed + SPEED_FLAGS_OPERAND),
        CALC_SPEED = core.readInteger(speed + SPEED_CALC_OPERAND),
        UNIT_TYPE = UNIT_TYPE,
        TYPE_COUNT = TYPE_COUNT,
        WADERS = waders,
        PERCENT = percent,
        RESUME = speed + SPEED_SITE + SPEED_SIZE,
      }), SPEED_SIZE)
    end
    local function newGame()
      for _, reset in ipairs(resets) do reset() end
    end
    modules["map-extensions"]:registerSection(MODULE_NAME, {
      initialize = newGame,
      deserialize = newGame,
      serialize = function() end,
    })
    for _, patch in ipairs(patches) do core.writeCode(patch[1], patch[2]) end
  end)
  patches = {}
  if not ok then
    log(ERROR, "Moat Wading could not start: " .. tostring(problem))
    return
  end
  log(INFO, string.format("Moat Wading: foot soldiers can cross moats (%d%% of marsh speed, heavy armour %d%%).", percent, heavyPercent))
end

return {
  enable = enable,
  disable = function(self, config) end,
}
