-- FASM sources. Upper-case names are filled in by init.lua.
local templates = {}

-- setDestinationForUnit, where the land route test has failed: the 5 bytes
-- mov eax, [esp+0x1C] / push eax before its jmp to "no route".
-- esi = UnitsState + unit*0x490, ebp = x, edi = y of the destination.
--
-- AREA_RESULT is 0 when no land route exists (it is not 0 when a ladder was only full).
-- A foot soldier then gets the game's own moat route mode (the one a unit standing in a
-- moat gets): the search walks path links plus moat water.
templates.wade = [[
  cmp word [esi + AREA_RESULT], 0
  jne no_route
  movsx eax, word [esi + UNIT_TYPE]
  cmp eax, TYPE_COUNT
  jae no_route
  cmp byte [WADERS + eax], 0
  je no_route
  mov dword [MOAT_MODE], 1
  call COST_OF
  mov [FORCE], eax
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 3
  mov [LOG + 4], esi
  mov [LOG + 8], ebp
  mov [LOG + 12], edi
  call PAD
  popfd
  popad
end if
if DEBUG = 1
  mov [PENDING], esi
end if
  jmp ROUTE
no_route:
  mov eax, [esp + 0x1C]
  push eax
  jmp RESUME
]]

-- calculateUnitMovementSpeed, after the marsh / water slow-down: the 11 bytes
-- mov eax, [esp+0x14] / mov byte [esi+FLAG_A13], 0. [esp+0x14] = the unit's tile.
-- CALC_SPEED is a delay (bigger is slower), CALC_SPEED + 2 the unit's own delay. The game's
-- marsh slow-down builds up over three updates as the unit sinks in (+3, +4, then +6). A foot
-- soldier standing in moat water or stepping into it (its next tile) gets the full marsh delay
-- at once, then times 100 / PERCENT (HEAVY_PERCENT for heavy armour: WADERS byte 2). A slower
-- delay the game already gave it (a group walking at its slowest member's pace) is kept.
templates.speed = [[
  push eax
  push ecx
  push edx
  movsx ecx, word [esi + UNIT_TYPE]
  cmp ecx, TYPE_COUNT
  jae leave_unit
  movzx ecx, byte [WADERS + ecx]
  test ecx, ecx
  jz leave_unit
  mov eax, [esp + 0x20]
  cmp eax, TILES
  jae next_tile
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jnz in_moat
next_tile:
  mov eax, [esi + NEXT_TILE]
  cmp eax, TILES
  jae leave_unit
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jz leave_unit
if FILL_ON = 1
  push eax
  push esi
  call FILL
  test eax, eax
  jnz leave_unit
end if
in_moat:
  mov edx, PERCENT
  cmp ecx, 2
  jne have_percent
  mov edx, HEAVY_PERCENT
have_percent:
  push edx
  movzx eax, word [esi + CALC_SPEED + 2]
  add eax, MARSH_DELAY
  imul eax, eax, 100
  xor edx, edx
  pop ecx
  div ecx
  cmp eax, 0xFFFF
  jbe write_check
  mov eax, 0xFFFF
write_check:
  movzx edx, word [esi + CALC_SPEED]
  cmp eax, edx
  jbe leave_unit
  mov [esi + CALC_SPEED], ax
leave_unit:
  pop edx
  pop ecx
  pop eax
  mov eax, [esp + 0x14]
  mov byte [esi + FLAG_A13], 0
  jmp RESUME
]]

-- findPathUsingClimbingWithHeightMargin16 (the moat route search), where it takes a tile from
-- its queue: the 7 bytes cmp eax, 0x78 / mov [esp+0x14], edx; the jg "give up" follows later.
-- eax = the tile's distance, ecx = the tile, edx / [esp+0x10] = y / x; ebx, edi, ebp are free.
-- The game gives up 120 steps from the start; LIMIT takes that place.
-- The search spreads one step at a time. To make it count time, a water tile is put back in the
-- queue (a step later each time) until the slow step is over: a step into, within or out of the
-- moat takes COST steps' time. After COST - 1 rounds the tile spreads to water (STAGE 1), after
-- as many again to land (STAGE 2). So tiles are still reached in order of time and the first
-- route found is the quickest. ROUNDS: per tile the weighted search's number (WEIGHTED, see
-- newWeighted) << 16 + rounds left, so a tile's wait starts afresh in every weighted search.
-- COST 1 (all the game's own searches) is the plain search; COST 0 keeps out of water.
-- A weighted search that has put tiles back more than REQUEUE_LIMIT times gives up (not found):
-- the probe sets the limit for its comparison, the actual route has none.
templates.reach = [[
  mov [esp + 0x14], edx
  mov dword [STAGE], 2
  cmp dword [COST], 1
  jbe compare
  test dword [ecx*4 + TILE_FLAGS], 0x40000000
  jz compare
  mov edi, [WEIGHTED]
  mov ebx, [ecx*4 + ROUNDS]
  mov ebp, ebx
  shr ebp, 16
  cmp ebp, edi
  je have_wait
  mov ebx, edi
  shl ebx, 16
  mov edi, [COST]
  lea ebx, [ebx + edi*2 - 2]
have_wait:
  test bx, bx
  jz compare
  inc dword [REQUEUES]
  mov edi, [REQUEUES]
  cmp edi, [REQUEUE_LIMIT]
  ja give_up
  movzx ebp, bx
  dec ebx
  mov [ecx*4 + ROUNDS], ebx
  lea ebx, [eax + 1]
  mov [ecx*2 + DISTANCES], bx
  mov edi, [esi + 0x1BB20]
  mov [esi + edi*2 + 0x6A380], dx
  mov ebx, [esp + 0x10]
  mov [esi + edi*2 + 0x917A0], bx
  mov [esi + edi*4 + 0x1BB40], ecx
  inc edi
  cmp edi, TILES
  jl tail_ok
  xor edi, edi
tail_ok:
  mov [esi + 0x1BB20], edi
  mov edi, [COST]
  dec edi
  cmp ebp, edi
  jne ADVANCE
  mov dword [STAGE], 1
compare:
  cmp eax, [LIMIT]
  jmp RESUME
give_up:
  cmp eax, -1
  jmp RESUME
]]

-- Called before every weighted search (COST above 1): its own number for ROUNDS, counted only by
-- the simulation's searches (the cursor's plain searches do not count), and its put-back count.
-- After 0xFFFF searches the numbers start again at 1 and ROUNDS is cleared.
templates.newWeighted = [[
  mov dword [REQUEUES], 0
  mov dword [REQUEUE_LIMIT], 0xFFFFFFFF
  inc dword [WEIGHTED]
  cmp dword [WEIGHTED], 0xFFFF
  jbe weighted_ok
  pushad
  xor eax, eax
  mov ecx, TILES
  mov edi, ROUNDS
  cld
  rep stosd
  popad
  mov dword [WEIGHTED], 1
weighted_ok:
  ret
]]

-- ... and where it reaches a new tile: the 7 bytes movzx edx, word [esi+0x1BB14]. ecx = the
-- tile it comes from, edi = the new one, ebx = the direction. Notes where each tile was reached
-- from. A step that could not be walked back (the game traces routes from their end) is refused.
templates.reached = [[
  test dword [edi*4 + TILE_FLAGS], 0x40000000
  jz dry_tile
  cmp dword [COST], 0
  je REJECT
  jmp accept
dry_tile:
  cmp dword [STAGE], 1
  je REJECT
  test dword [ecx*4 + TILE_FLAGS], 0x40000000
  jnz accept
  lea eax, [ebx + 4]
  and eax, 7
  mov al, [eax + MASKS]
  test [edi + LINKS], al
  jz REJECT
accept:
  mov [edi*4 + PARENT], ecx
  movzx edx, word [esi + 0x1BB14]
  jmp RESUME
]]

-- esi = a foot soldier -> eax = how many land steps one step in the moat takes it (at least 1),
-- from its delay per step on land and in the moat (as the speed hook sets it), rounded.
templates.costOf = [[
  push ecx
  push edx
  push ebx
  mov ebx, PERCENT
  movsx eax, word [esi + UNIT_TYPE]
  cmp byte [WADERS + eax], 2
  jne have_percent
  mov ebx, HEAVY_PERCENT
have_percent:
  movzx ecx, word [esi + OWN_SPEED]
  test ecx, ecx
  jnz have_speed
  inc ecx
have_speed:
  imul ebx, ecx
  lea eax, [ecx + MARSH_DELAY]
  imul eax, eax, 100
  mov edx, ebx
  shr edx, 1
  add eax, edx
  xor edx, edx
  div ebx
  test eax, eax
  jnz have_cost
  inc eax
have_cost:
  pop ebx
  pop edx
  pop ecx
  ret
]]

-- recomputeAttackInfo, the AI's list of enemy walls to hack at: for each wall tile it asks
-- calculateCanPlayerUnitsNavigateToAreaFromArea(player, startArea, neighbourArea, 0) for the
-- four straight neighbours. Moat water has area 0, so a wall behind a moat never made the
-- list. This replaces that one call: for area 0 it answers whether the neighbour is moat
-- water that foot soldiers can wade to from the start area. The caller's edi is the
-- direction index and ebp the wall tile.
-- canNavigateFunctionReturnsArea floods the moat from the tile and stops at a shore whose
-- area reaches the start area. Every water tile it queued gets the answer (same moat), so
-- each moat is flooded once per list (pass = game tick + player + start area).
templates.wallReach = [[
  cmp dword [esp + 0x0C], 0
  jne ORIGINAL
  pushad
  mov eax, [SOME_Y]
  lea eax, [edi + eax*8]
  mov eax, [DIRS + eax*4]
  add eax, ebp
  cmp eax, TILES
  jae unreachable
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jz unreachable
  mov ebx, eax
  mov edx, [TICKS]
  cmp edx, [LAST_TICK]
  jne new_pass
  mov edx, [esp + 0x24]
  cmp edx, [LAST_PLAYER]
  jne new_pass
  mov edx, [esp + 0x28]
  cmp edx, [LAST_START]
  je same_pass
new_pass:
  mov edx, [TICKS]
  mov [LAST_TICK], edx
  mov edx, [esp + 0x24]
  mov [LAST_PLAYER], edx
  mov edx, [esp + 0x28]
  mov [LAST_START], edx
  add dword [PASS], 2
same_pass:
  mov edx, [STAMPS + ebx*4]
  mov ecx, edx
  and ecx, 0xFFFFFFFE
  cmp ecx, [PASS]
  jne flood
  and edx, 1
  mov eax, edx
  jmp answer
flood:
  mov ecx, PATHFINDER
  push dword [ecx + 0x44]
  push dword [ecx + 0x48]
  push dword [ecx + 0x4C]
  movsx eax, word [Y_OF_TILE + ebx*2]
  lea edx, [eax + eax*2]
  mov ecx, ebx
  sub ecx, [ROW_START + edx*4]
  push eax
  push ecx
  push dword [esp + 0x3C]
  push dword [esp + 0x3C]
  mov ecx, PATHFINDER
  call MOAT_FLOOD
  mov ecx, PATHFINDER
  pop dword [ecx + 0x4C]
  pop dword [ecx + 0x48]
  pop dword [ecx + 0x44]
  xor edx, edx
  test eax, eax
  setnz dl
  mov esi, [PASS]
  or esi, edx
  mov edi, [ecx + 0x1BB20]
  cmp edi, TILES
  ja marked
  lea ebp, [ecx + 0x1BB40]
  xor eax, eax
mark_next:
  cmp eax, edi
  jae marked
  mov ecx, [ebp + eax*4]
  cmp ecx, TILES
  jae skip_mark
  mov [STAMPS + ecx*4], esi
skip_mark:
  inc eax
  jmp mark_next
marked:
  mov [STAMPS + ebx*4], esi
  mov eax, edx
  jmp answer
unreachable:
  xor eax, eax
answer:
  mov [esp + 0x1C], eax
  popad
  ret 0x10
]]

-- findEnemyWalls, the loop over the wall list: the 10 bytes mov eax, [edi] (the spot to
-- stand on) / movsx esi, word [eax*2+Y_OF_TILE]. ebx = unit*0x490.
-- A spot in moat water is passed over by units that cannot wade (knights, siege towers ...)
-- and, for a while, by everyone after a unit could not find a way to it.
templates.wallPick = [[
  mov eax, [edi]
  cmp eax, TILES
  jae keep
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jz keep
  movsx esi, word [ebx + UNIT_TYPE_AT]
  cmp esi, TYPE_COUNT
  jae pass_over
  cmp byte [WADERS + esi], 0
  je pass_over
  mov esi, [BLOCKED + eax*4]
  test esi, esi
  jz keep
  neg esi
  add esi, [TICKS]
  inc esi
  cmp esi, HOLD
  jb pass_over
keep:
  movsx esi, word [eax*2 + Y_OF_TILE]
  jmp RESUME
pass_over:
  jmp NEXT_ENTRY
]]

-- assignAttackTargetsForTribe, after setDestinationForUnit failed: the 9 bytes
-- mov word [edi+LOGICAL_STATE], 3 (the game removes the unit). ebx = x, ebp = y of the spot,
-- [esp+0x2C] = the target kind (0x3F2 = walls).
-- For a wall spot in moat water the unit is kept and the spot is put on hold instead.
templates.wallFail = [[
  cmp dword [esp + 0x2C], 0x3F2
  jne remove_unit
  lea eax, [ebp + ebp*2]
  mov eax, [ROW_START + eax*4]
  add eax, ebx
  cmp eax, TILES
  jae remove_unit
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jz remove_unit
  mov edx, [TICKS]
  inc edx
  mov [BLOCKED + eax*4], edx
  jmp RESUME
remove_unit:
  mov word [edi + LOGICAL_STATE], 3
  jmp RESUME
]]

-- giveTribeMoveInstruction (player and AI move orders), where it checks the clicked tile's
-- area: the 11 bytes cmp dword [esp+0x24], 0 / jle <drop order>. ebx = the group leader,
-- [esp+0x3C] = the clicked tile. A click on moat water (area 0) used to drop the order; for
-- a group led by a foot soldier every unit is now sent to the tile itself (STRAIGHT, the
-- game's own branch for a group whose leader stands in a moat), and each one wades there.
templates.moveToWater = [[
  cmp dword [esp + 0x24], 0
  jg RESUME
  mov eax, [esp + 0x3C]
  cmp eax, TILES
  jae drop_order
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jz drop_order
  mov eax, ebx
  imul eax, eax, 0x490
  movsx eax, word [eax + UNIT_TYPE_AT]
  cmp eax, TYPE_COUNT
  jae drop_order
  cmp byte [WADERS + eax], 0
  je drop_order
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 1
  mov [LOG + 4], ebx
  mov [LOG + 8], edi
  mov [LOG + 12], ebp
  call PAD
  popfd
  popad
end if
  jmp STRAIGHT
drop_order:
  jmp DROP
]]

-- giveTribeMoveInstruction, after its area test from the leader's area to the target's
-- failed: the 10 bytes test eax, eax / jne <found> / push ebx / mov ecx, PATHFINDER.
-- The game then walks the group to the nearest reachable spot instead, so it stops at the
-- moat. A group led by a foot soldier is sent STRAIGHT to the tile instead.
templates.moveAcross = [[
  test eax, eax
  jnz found_land
  mov eax, ebx
  imul eax, eax, 0x490
  movsx eax, word [eax + UNIT_TYPE_AT]
  cmp eax, TYPE_COUNT
  jae nearest_spot
  cmp byte [WADERS + eax], 0
  je nearest_spot
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 2
  mov [LOG + 4], ebx
  mov [LOG + 8], edi
  mov [LOG + 12], ebp
  call PAD
  popfd
  popad
end if
  jmp STRAIGHT
nearest_spot:
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 6
  mov [LOG + 4], ebx
  mov [LOG + 8], edi
  mov [LOG + 12], ebp
  call PAD
  popfd
  popad
end if

  push ebx
  mov ecx, PATHFINDER
  jmp RESUME
found_land:
  push eax
  mov eax, ebx
  imul eax, eax, 0x490
  movsx eax, word [eax + UNIT_TYPE_AT]
  cmp eax, TYPE_COUNT
  jae keep_found
  cmp byte [WADERS + eax], 0
  je keep_found
  imul eax, ebx, 0x490
  add eax, UNITS
  push eax
  push ebp
  push edi
  mov eax, ebx
  imul eax, eax, 0x490
  movsx ecx, word [eax + UNIT_Y_AT]
  push ecx
  movsx ecx, word [eax + UNIT_X_AT]
  push ecx
  call PROBE
  test eax, eax
  je keep_found
  pop eax
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 11
  mov [LOG + 4], ebx
  mov [LOG + 8], edi
  mov [LOG + 12], ebp
  call PAD
  popfd
  popad
end if
  jmp STRAIGHT
keep_found:
  pop eax
  jmp FOUND
]]

-- The move cursor for selected troops (the click handler that also sends the order), right
-- after its land route test: the 6 bytes mov edx, [MOUSE_TILE]. ebx = 1 when the first
-- selected soldier (ebp, a unit index, <= 0 for none) can reach the tile, esi = the tile's
-- wall/keep flags. When ebx is 0 the cursor turns into "can't go there" and a click sends no
-- order at all. A foot soldier gets 1 for moat water or open ground (area not 0) too.
-- The search's answer is kept for the same soldier, tile and target for CURSOR_TICKS game ticks,
-- but not when the button goes up after a click (RELEASED, CLICK_STARTED): that sends the order.
templates.cursor = [[
if DEBUG = 1
  mov [LOG_BEFORE], ebx
end if
  test ebx, ebx
  jnz resume_cursor
  test ebp, ebp
  jle resume_cursor
  test esi, esi
  jnz resume_cursor
  imul eax, ebp, 0x490
  movsx eax, word [eax + UNIT_TYPE_AT]
  cmp eax, TYPE_COUNT
  jae resume_cursor
  cmp byte [WADERS + eax], 0
  je resume_cursor
  mov eax, [MOUSE_TILE]
  cmp eax, TILES
  jae resume_cursor
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jnz can_wade
  imul edx, ebp, 0x490
  mov edx, [edx + UNIT_TILE_AT]
  cmp eax, [CACHE_TILE]
  jne cursor_search
  cmp ebp, [CACHE_UNIT]
  jne cursor_search
  cmp edx, [CACHE_FROM]
  jne cursor_search
  cmp dword [RELEASED], 0
  je hover
  cmp dword [CLICK_STARTED], 0
  jne cursor_search
hover:
  push eax
  mov eax, [TICKS]
  sub eax, [CACHE_TICK]
  cmp eax, CURSOR_TICKS
  pop eax
  jae cursor_search
  cmp dword [CACHE_RESULT], 0
  jne can_wade
  jmp resume_cursor
cursor_search:
  mov [CACHE_TILE], eax
  mov [CACHE_UNIT], ebp
  mov [CACHE_FROM], edx
  push eax
  mov eax, [TICKS]
  mov [CACHE_TICK], eax
  pop eax
  pushad
  push 0
  push CURSOR_TILES
  movsx ecx, word [eax*2 + Y_OF_TILE]
  push ecx
  lea edx, [ecx + ecx*2]
  sub eax, [edx*4 + ROWS]
  push eax
  imul edx, ebp, 0x490
  movsx ecx, word [edx + UNIT_Y_AT]
  push ecx
  movsx ecx, word [edx + UNIT_X_AT]
  push ecx
  mov ecx, PATHFINDER
  call MOAT_SEARCH
  mov [CACHE_RESULT], eax
  popad
  cmp dword [CACHE_RESULT], 0
  je resume_cursor
can_wade:
  mov ebx, 1
resume_cursor:
if DEBUG = 1
  mov edx, [MOUSE_TILE]
  cmp edx, [LAST_TILE]
  je no_cursor_log
  mov [LAST_TILE], edx
  pushad
  pushfd
  mov dword [LOG], 9
  mov [LOG + 4], ebp
  mov [LOG + 8], edx
  mov [LOG + 12], ebx
  call PAD
  popfd
  popad
no_cursor_log:
end if
  mov edx, [MOUSE_TILE]
  jmp RESUME
]]

-- Log only: giveTribeMoveInstructionHumans(tribe, x, y, ...), the player's move orders.
-- The 8 bytes mov edx, [esp+4] / mov ecx, [esp+0x14].
templates.humanOrder = [[
  pushad
  pushfd
  mov dword [LOG], 8
  mov eax, [esp + 0x28]
  mov [LOG + 4], eax
  mov eax, [esp + 0x2C]
  mov [LOG + 8], eax
  mov eax, [esp + 0x30]
  mov [LOG + 12], eax
  call PAD
  popfd
  popad
  mov edx, [esp + 4]
  mov ecx, [esp + 0x14]
  jmp RESUME
]]

-- probe(x, y, x2, y2, unit), stdcall, returns 1 when wading is worth it. Cheapest test first:
-- 1. Walk straight at the target over path links. If that works no route is shorter: no.
-- 2. No moat water anywhere on the map (looked up once per game tick, WATER_TICK): no.
-- 3. The quickest route, water steps counted at the unit's own cost. None, or a dry one: no.
--    When that search puts tiles back more than BUDGET times, the plain moat search's route
--    (every step counted as 1) stands in for it, its steps times the unit's cost as the time.
--    That is no less than the quickest route's time: when step 4 finds no dry route within it,
--    yes. When it finds one, the quickest route is searched without the limit and 3 and 4 run
--    again with its time.
-- 4. The same search kept out of water, up to 100 + DETOUR % of the time found in 3 (so it
--    stays small). It arrives: no. Otherwise yes, with the cost left in PCOST for the route.
-- Both searches count alike, so their times compare. (Up to 1.0.17 the way round came from
-- the path link search, which counts a diagonal step as 2 and gives up at 800.)
templates.probe = [[
  push ebp
  mov ebp, esp
  pushad
  mov dword [RESULT], 0
  mov dword [WADE_STEPS], 0
  mov dword [LAND_STEPS], 0
  mov eax, [ebp + 20]
  lea eax, [eax + eax*2]
  mov eax, [eax*4 + ROWS]
  add eax, [ebp + 16]
  cmp eax, TILES
  jae probe_done
  mov [TARGET], eax
  mov ecx, [ebp + 8]
  mov edx, [ebp + 12]
  lea eax, [edx + edx*2]
  mov eax, [eax*4 + ROWS]
  add eax, ecx
  cmp eax, TILES
  jae probe_done
  mov [START], eax
walk:
  cmp eax, [TARGET]
  je probe_done
  xor esi, esi
  cmp ecx, [ebp + 16]
  je walk_y
  setl bl
  movzx esi, bl
  lea esi, [esi*2 - 1]
walk_y:
  xor edi, edi
  cmp edx, [ebp + 20]
  je walk_dir
  setl bl
  movzx edi, bl
  lea edi, [edi*2 - 1]
walk_dir:
  xor ebx, ebx
walk_find:
  cmp [ebx*8 + DIR_X], si
  jne walk_other
  cmp [ebx*8 + DIR_Y], di
  je walk_step
walk_other:
  inc ebx
  cmp ebx, 8
  jl walk_find
  jmp walk_blocked
walk_step:
  mov bl, [ebx + MASKS]
  test [eax + LINKS], bl
  jz walk_blocked
  add ecx, esi
  add edx, edi
  lea eax, [edx + edx*2]
  mov eax, [eax*4 + ROWS]
  add eax, ecx
  jmp walk
walk_blocked:
  mov eax, [TICKS]
  cmp eax, [WATER_TICK]
  je water_known
  mov [WATER_TICK], eax
  mov dword [WATER_SEEN], 0
  xor eax, eax
find_water:
  test dword [eax*4 + TILE_FLAGS], 0x40000000
  jnz water_found
  inc eax
  cmp eax, TILES
  jb find_water
  jmp water_known
water_found:
  mov dword [WATER_SEEN], 1
water_known:
  cmp dword [WATER_SEEN], 0
  je probe_done
  mov esi, [ebp + 24]
  call COST_OF
  mov [PCOST], eax
  mov [COST], eax
  call NEW_WEIGHTED
  mov dword [REQUEUE_LIMIT], BUDGET
  call search
  test eax, eax
  jnz wade_found
  cmp dword [REQUEUES], BUDGET
  jbe probe_done
  mov dword [COST], 1
  call search
  test eax, eax
  jz probe_done
wade_found:
  mov ebx, [TARGET]
  movzx eax, word [ebx*2 + DISTANCES]
  mov [WADE_STEPS], eax
  mov ecx, TILES
trace_loop:
  test dword [ebx*4 + TILE_FLAGS], 0x40000000
  jnz route_wet
  cmp ebx, [START]
  je probe_done
  mov ebx, [ebx*4 + PARENT]
  dec ecx
  jnz trace_loop
  jmp probe_done
route_wet:
  cmp dword [COST], 1
  jne have_time
  imul eax, [PCOST]
have_time:
  imul eax, eax, 100 + DETOUR
  xor edx, edx
  mov ecx, 100
  div ecx
  cmp eax, REACH
  jbe have_limit
  mov eax, REACH
have_limit:
  mov [LIMIT], eax
  mov dword [COST], 0
  call search
  test eax, eax
  jz probe_wade
  mov eax, [REQUEUES]
  cmp eax, [REQUEUE_LIMIT]
  jbe land_found
  call NEW_WEIGHTED
  mov eax, [PCOST]
  mov [COST], eax
  mov dword [LIMIT], REACH
  call search
  test eax, eax
  jnz wade_found
  jmp probe_done
land_found:
  mov eax, [TARGET]
  movzx eax, word [eax*2 + DISTANCES]
  mov [LAND_STEPS], eax
  jmp probe_done
probe_wade:
  mov dword [RESULT], 1
probe_done:
  mov dword [COST], 1
  mov dword [LIMIT], REACH
if DEBUG = 1
  cmp dword [WADE_STEPS], 0
  je probe_quiet
  pushfd
  mov dword [LOG], 12
  mov eax, [ebp + 16]
  mov [LOG + 4], eax
  mov eax, [ebp + 20]
  mov [LOG + 8], eax
  mov eax, [RESULT]
  mov [LOG + 12], eax
  mov eax, [WADE_STEPS]
  mov [LOG + 16], eax
  mov eax, [LAND_STEPS]
  mov [LOG + 20], eax
  call PAD
  popfd
probe_quiet:
end if
  popad
  mov eax, [RESULT]
  pop ebp
  ret 20
search:
  push 0
  push PROBE_TILES
  push dword [ebp + 20]
  push dword [ebp + 16]
  push dword [ebp + 12]
  push dword [ebp + 8]
  mov ecx, PATHFINDER
  call MOAT_SEARCH
  ret
]]

-- giveTribeMoveInstruction after the target tile checks, at push eax / call
-- getFirstUnitInTribeThatIsOnXTerrain (6 bytes). ebx = the leader, [esp+0x2C] / [esp+0x28] its
-- x / y, edi / ebp the target. When the leader is a foot soldier the probe decides (areas are
-- no guide: a soldier in the moat and moat tiles share one, gates join others); when wading
-- wins the order goes the straight way (applyMoveCommand...), so
-- every unit gets its own route from setDestinationForUnit, where the moat is handled. The
-- game's group route would only look for a way over land and drop the order.
templates.orderArea = [[
  push eax
  mov eax, ebx
  imul eax, eax, 0x490
  movsx eax, word [eax + UNIT_TYPE_AT]
  cmp eax, TYPE_COUNT
  jae keep_order
  cmp byte [WADERS + eax], 0
  je keep_order
  imul eax, ebx, 0x490
  add eax, UNITS
  push eax
  push ebp
  push edi
  push dword [esp + 0x28 + 16]
  push dword [esp + 0x2C + 20]
  call PROBE
  test eax, eax
  jz keep_order
  pop eax
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 11
  mov [LOG + 4], ebx
  mov [LOG + 8], edi
  mov [LOG + 12], ebp
  call PAD
  popfd
  popad
end if
  jmp STRAIGHT
keep_order:
  pop eax
  push eax
  call FIRST_UNIT
  jmp RESUME
]]

-- despawnUnreachableUnit(unit), thiscall on UnitsState, ret 4: makes a unit that stands on a
-- building tile (flag 0x100) without a route vanish. A unit on a moat route (cannotClimb set)
-- whose moat is removed under it stops instead. First 6 bytes: mov edx, [esp+4] / mov eax, edx.
templates.keepWader = [[
  mov edx, [esp + 4]
  imul eax, edx, 0x490
  add eax, ecx
  cmp word [eax + CANNOT_CLIMB], 0
  je despawn_check
  movsx eax, word [eax + UNIT_TYPE]
  cmp eax, TYPE_COUNT
  jae despawn_check
  cmp byte [WADERS + eax], 0
  je despawn_check
  ret 4
despawn_check:
  mov eax, edx
  jmp RESUME
]]

-- setDestinationForUnit where the unit and its destination are in the same area (an own
-- gate joins both sides of the moat): mov eax, [esp+0x20] / cmp eax, edx / je SAME, 12 bytes.
-- Only for setDestinationForUnit's mode 0 ([esp+0x28]; tunnelers dig with mode 2 and must not
-- tunnel across a moat). For a foot soldier the probe decides; when wading wins, moat mode is
-- switched on and FORCE makes the route search take the moat route.
templates.sameArea = [[
  mov eax, [esp + 0x20]
  cmp eax, edx
  jne RESUME
  cmp dword [esp + 0x28], 0
  jne SAME
  cmp dword [MOAT_MODE], 0
  jne SAME
  movsx eax, word [esi + UNIT_TYPE]
  cmp eax, TYPE_COUNT
  jae SAME
  cmp byte [WADERS + eax], 0
  je SAME
  push esi
  push edi
  push ebp
  movsx eax, word [esi + UNIT_Y]
  push eax
  movsx eax, word [esi + UNIT_X]
  push eax
  call PROBE
  test eax, eax
  jz SAME
  mov dword [MOAT_MODE], 1
  mov eax, [PCOST]
  mov [FORCE], eax
if DEBUG = 1
  pushad
  pushfd
  mov eax, [esp + 0x28 + 0x24]
  mov [LOG + 16], eax
  mov dword [LOG], 13
  mov [LOG + 4], esi
  mov [LOG + 8], ebp
  mov [LOG + 12], edi
  call PAD
  popfd
  popad
  mov [PENDING], esi
end if
  jmp SAME
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 10
  mov [LOG + 4], esi
  mov [LOG + 8], ebp
  mov [LOG + 12], edi
  call PAD
  popfd
  popad
  mov [PENDING], esi
end if
  jmp SAME
]]

-- doPathfinding where it picks its search (13 bytes: cmp [esi+0x80], edi / mov [esi+0x1BB3C],
-- edi / push edi; the je after them reads the cmp's flags). With FORCE set (once), the moat
-- search makes the route instead of whichever search the game would pick - the path link
-- search player soldiers use knows no moats - and the route is traced in moat mode
-- (climbIsIllegal is on). Searches in the all-assassins mode (+0x88, Smarter Pathing's climbing
-- choice) are left to the game.
-- FORCE holds what a moat step costs the unit (see reach). A unit already standing in a moat has
-- moat mode on without FORCE and gets the same search with the usual cost.
-- The game traces the route back from its end over DISTANCES, by steps of 1 or 2, so the route
-- (PARENT) is numbered again 2 apart under a new search number that no other tile has.
-- esi = the route search state; its +8/+0xC/+0x10/+0x14 = x, y, x2, y2, +4 the search number.
templates.searchPick = [[
  mov [esi + 0x1BB3C], edi
  cmp dword [FORCE], 0
  jne moat_route
  cmp dword [esi + 0x84], 0
  je game_search
  cmp dword [esi + 0x80], 0
  jne game_search
  cmp dword [esi + 0x88], 0
  jne game_search
  mov dword [COST], USUAL_COST
  jmp search
game_search:
  cmp dword [esi + 0x80], edi
  push edi
  jmp RESUME
moat_route:
  cmp dword [esi + 0x84], 0
  jne moat_mode_on
  mov dword [FORCE], 0
  jmp game_search
moat_mode_on:
  cmp dword [esi + 0x88], 0
  jne game_search
  mov eax, [FORCE]
  mov [COST], eax
  mov dword [FORCE], 0
search:
  call NEW_WEIGHTED
  push 0
  push 100000
  push dword [esi + 0x14]
  push dword [esi + 0x10]
  push dword [esi + 0xC]
  push dword [esi + 8]
  mov ecx, esi
  call MOAT_SEARCH
  mov dword [COST], 1
  test eax, eax
  jz AFTER
  pushad
  mov eax, [esi + 0xC]
  lea eax, [eax + eax*2]
  mov edi, [eax*4 + ROWS]
  add edi, [esi + 8]
  mov eax, [esi + 0x14]
  lea eax, [eax + eax*2]
  mov ebp, [eax*4 + ROWS]
  add ebp, [esi + 0x10]
  mov ecx, 1
  mov eax, ebp
count_loop:
  cmp eax, edi
  je counted
  mov eax, [eax*4 + PARENT]
  add ecx, 2
  cmp ecx, 32000
  jb count_loop
  jmp numbered
counted:
  inc dword [esi + 4]
  mov edx, [esi + 4]
number_loop:
  mov [ebp*2 + DISTANCES], cx
  mov [ebp*2 + VISITED], dx
  cmp ebp, edi
  je numbered
  mov ebp, [ebp*4 + PARENT]
  sub ecx, 2
  jmp number_loop
numbered:
  popad
  jmp AFTER
]]

-- The route tracer (walks back from the end, looking at all 8 neighbours for the tile before),
-- where it takes a neighbour: 10 bytes mov [esp+0x28], edx / mov [esp+0x24], edi / mov ebx, ecx.
-- It went on looking from the tile just taken and could skip that one, cutting a wall's corner.
-- On a moat route (mode 2) the first match is the right one, so the look round ends there.
templates.traceStep = [[
  mov [esp + 0x28], edx
  mov [esp + 0x24], edi
  mov ebx, ecx
  cmp dword [esp + 0x30], 2
  jne RESUME
  mov ecx, 7
  jmp RESUME
]]

-- setDestinationForUnit where the land test found a connection through a gatehouse or ladder
-- (climb data): the 7 bytes mov edx, [esp+0x20] / movsx ecx, ax after its je. ax = that
-- test's result (kept), esi = the unit, ebp / edi = the destination. For a foot soldier the
-- probe decides: when wading saves enough of the walk round, the unit takes the moat route
-- like the wade hook does. Otherwise the game's gate / ladder route follows unchanged.
templates.preferWading = [[
  push eax
  movsx eax, word [esi + UNIT_TYPE]
  cmp eax, TYPE_COUNT
  jae keep_climb
  cmp byte [WADERS + eax], 0
  je keep_climb
  push esi
  push edi
  push ebp
  movsx eax, word [esi + UNIT_Y]
  push eax
  movsx eax, word [esi + UNIT_X]
  push eax
  call PROBE
  test eax, eax
  je keep_climb
  pop eax
  mov dword [MOAT_MODE], 1
  mov eax, [PCOST]
  mov [FORCE], eax
if DEBUG = 1
  pushad
  pushfd
  mov dword [LOG], 10
  mov [LOG + 4], esi
  mov [LOG + 8], ebp
  mov [LOG + 12], edi
  call PAD
  popfd
  popad
  mov [PENDING], esi
end if
  jmp ROUTE
keep_climb:
  pop eax
  mov edx, [esp + 0x20]
  movsx ecx, ax
  jmp RESUME
]]

-- Log only (the "log moat orders" setting). setDestinationForUnit right after a route was
-- found: the 7 bytes movzx ecx, word [esi + UNIT_Y]; eax = the route's length. A unit
-- sent on a moat route (PENDING) gets a line.
templates.routeFound = [[
  cmp dword [MOAT_MODE], 0
  je resume_found
  cmp esi, [PENDING]
  jne resume_found
  pushad
  pushfd
  mov dword [LOG], 4
  mov [LOG + 4], esi
  mov [LOG + 8], eax
  call PAD
  popfd
  popad
  mov dword [PENDING], 0
resume_found:
  movzx ecx, word [esi + UNIT_Y]
  jmp RESUME
]]

-- ... and where it gives up (no route): the 10 bytes mov ecx, [esp+0x14] /
-- mov [MOAT_MODE], ebx (ebx = 0).
templates.routeFailed = [[
  cmp dword [MOAT_MODE], 0
  je resume_failed
  cmp esi, [PENDING]
  jne resume_failed
  pushad
  pushfd
  mov dword [LOG], 5
  mov [LOG + 4], esi
  call PAD
  popfd
  popad
  mov dword [PENDING], 0
resume_failed:
  mov ecx, [esp + 0x14]
  mov [MOAT_MODE], ebx
  jmp RESUME
]]

-- findPathUsingClimbingWithHeightMargin16, a step without a path link (test ebp, 0x100 / jne,
-- 12 bytes): ecx = this tile, edi = the next, ebx = the direction, [esp+0x10] / [esp+0x14] this
-- tile's x / y, eax and edx free. A diagonal step is refused when a tile beside the corner
-- holds a wall, building or anything else a unit cannot step out of the moat onto, so units in
-- a moat do not slip between two walls that meet at a corner.
templates.moatCorner = [[
  test ebp, 0x100
  jnz REJECT
  test ebp, 0x40000000
  jnz from_water
  test ebp, 0x0A5014B1          ; the game cannot trace a route from here into the moat
  jnz REJECT
from_water:
  movsx eax, word [ebx*8 + DIR_X]
  test eax, eax
  jz corner_ok
  movsx edx, word [ebx*8 + DIR_Y]
  test edx, edx
  jz corner_ok
  push ecx
  add eax, [esp + 4 + 0x10]
  cmp eax, 399
  ja corner_block
  mov ecx, [esp + 4 + 0x14]
  lea ecx, [ecx + ecx*2]
  add eax, [ecx*4 + ROWS]
  test dword [eax*4 + FLAGS], BLOCKERS
  jnz corner_block
  add edx, [esp + 4 + 0x14]
  cmp edx, 399
  ja corner_block
  lea edx, [edx + edx*2]
  mov eax, [edx*4 + ROWS]
  add eax, [esp + 4 + 0x10]
  test dword [eax*4 + FLAGS], BLOCKERS
  jnz corner_block
  pop ecx
corner_ok:
  jmp RESUME
corner_block:
  pop ecx
  jmp REJECT
]]

-- fill(unit, tile), stdcall, returns 1 when the unit was stopped to fill (only eax changes).
-- Called from the speed hook for a foot soldier standing on land whose next tile is moat water.
-- A digger whose next tile belongs to another team's finished moat (an entry the game's own fill
-- search would take: state 2, under 100 % filled) is stopped and set idle with the game's fill
-- order (what giveTribeAnInstruction's order 7 writes), aimed at that tile. Its idle update then
-- looks for the nearest such tile near that aim (findNearestFriendlyMoatTileForDigging mode 2),
-- walks to its shore spot and fills it, the game's way. Its own moat or an ally's is waded.
templates.fill = [[
  push ebx
  push ecx
  push edx
  push esi
  push edi
  mov esi, [esp + 24]
  mov edi, [esp + 28]
  movsx eax, word [esi + UNIT_TYPE]
  cmp eax, TYPE_COUNT
  jae fill_no
  cmp byte [DIGGERS + eax], 0
  je fill_no
  push edi
  mov ecx, TILE_MAP
  call OWNED_MOAT
  test eax, eax
  jle fill_no
  shl eax, 4
  lea ebx, [eax + TILE_MAP + MOAT_ENTRIES]
  cmp byte [ebx + 0xE], 2
  jne fill_no
  movsx eax, byte [ebx + 0xF]
  cmp eax, 100
  jge fill_no
  movsx eax, byte [ebx + 0xC]
  test eax, eax
  jle fill_no
  mov eax, [eax*4 + TEAMS]
  movsx ecx, word [esi + UNIT_OWNER]
  cmp eax, [ecx*4 + TEAMS]
  je fill_no
  xor eax, eax
  mov [esi + STOP_1], ax
  mov [esi + STOP_2], ax
  mov [esi + STOP_3], ax
  mov [esi + STOP_4], ax
  mov [esi + BEHAVIOUR], ax
  mov [esi + JOB], eax
  mov [esi + CLEAR_1], ax
  mov [esi + CLEAR_2], ax
  mov [esi + CLEAR_3], ax
  mov word [esi + ORDER], ORDER_FILL
  movzx ecx, word [edi*2 + Y_OF_TILE]
  lea edx, [ecx + ecx*2]
  mov eax, edi
  sub eax, [edx*4 + ROWS]
  mov [esi + TARGET_X], ax
  mov [esi + TARGET_Y], cx
  mov [esi + DEST_X], ax
  mov [esi + DEST_Y], cx
  mov eax, 1
  jmp fill_out
fill_no:
  xor eax, eax
fill_out:
  pop edi
  pop esi
  pop edx
  pop ecx
  pop ebx
  ret 8
]]

return templates
