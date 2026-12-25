-- Tests for the police radio (lib/voices.lua): who speaks, what waits, how much is said. The clip names come from the real script.
-- python dev_tests/run_lua.py dev_tests/voices_test.lua [show]     show = prints a chase as a dialogue
local V = dofile('policecommand/lua/ge/extensions/policecommand/lib/voices.lua')
local show = arg and arg[1] == 'show'

local names, words, length = {}, {}, {}
for row in io.lines('voice_lines/Police voice lines.csv') do -- voice, clip, text, when, pieces
  local name, rest = row:gsub('^"[^"]*"', ''):match('^[^,]*,([%w_]+),(.*)$')
  if name and name:match('_%d+b?$') then
    local text = rest:match('^"([^"]*)"') or rest:match('^([^,]*)')
    names[#names + 1], words[name], length[name] = name, text, 0.8 + #text / 14
  end
end
assert(#names > 500, 'script not found')

local bad, good = 0, 0
local function check(ok, what) if ok then good = good + 1 else bad = bad + 1; print('FAILED: ' .. what) end end

math.randomseed(5)
local function radio(list)
  local log = {}
  local r
  r = V.new(list or names, function(name) log[#log + 1] = {name = name, from = r.time, till = r.time + length[name]} return length[name] end)
  return r, log
end
local function crew(...)
  local units = {}
  for _, seat in ipairs {...} do units[#units + 1] = {seat = seat, team = seat > 4 and 2 or 1} end
  return units
end
local function run(r, seconds) for _ = 1, seconds * 30 do r:update(1 / 30) end end
local function said(log) local t = {} for i, l in ipairs(log) do t[i] = l.name:gsub('_%d+b?$', '') end return table.concat(t, ' ') end
local function has(log, pattern) return said(log):find(pattern) ~= nil end

-- the chain of command
do
  local r, log = radio(); r:crew(crew(1, 2, 3, 5, 6))
  check(r:news {event = 'pursuit', seat = 1, team = 1}, 'pursuit is accepted'); run(r, 9)
  check(said(log) == 'a1_pursuit cmd_pursuit', 'the leader calls the pursuit in, Command answers: ' .. said(log))
end
do
  local r, log = radio(); r:crew(crew(1, 2, 3))
  r:news {event = 'stuck', seat = 3, team = 1}; run(r, 9)
  check(said(log) == 'a3_stuck a1_ack', 'a member reports to the leader: ' .. said(log))
end
do
  local r, log = radio(); r:crew(crew(1, 2, 3))
  r:news {event = 'pit', seat = 2}; run(r, 9)
  check(said(log) == 'a2_pit a1_pit_go', 'the leader clears a member to pit: ' .. said(log))
  r, log = radio(); r:crew(crew(5, 6)); r:news {event = 'pit', seat = 5}; run(r, 9)
  check(said(log) == 'b1_pit cmd_pit_go', 'Command clears a leader to pit: ' .. said(log))
end
do
  local r, log = radio(); r:crew(crew(1, 2, 3))
  r:news {event = 'box', team = 1, spots = {[2] = 'front', [3] = 'left'}}; run(r, 15)
  check(said(log):match('^a1_box a1_spot_2front_3left a[23]_ack$'), 'box, places, answer: ' .. said(log))
  r, log = radio(); r:crew(crew(1)); r:news {event = 'box', team = 1}; run(r, 9)
  check(said(log) == 'a1_box', 'nobody there to answer: ' .. said(log))
end
do -- seat 1 is gone: seat 2 leads, and has no leader's voice
  local r, log = radio(); r:crew(crew(2, 3))
  r:news {event = 'box', team = 1}; run(r, 9)
  check(said(log) == 'cmd_order_box_alpha a2_ack', 'Command passes the order on: ' .. said(log))
  check(not has(log, 'a1_'), 'nobody speaks as Alpha One')
end
do -- a car that is out stays silent, except to say so
  local r, log = radio(); r:crew(crew(1, 2, 3))
  r:news {event = 'joining', seat = 2}; r:news {event = 'stuck', seat = 3}
  local units = crew(1, 2, 3); units[2].out, units[3].gone = true, true
  r:crew(units); run(r, 8)
  check(#log == 0, 'cars that are out do not report: ' .. said(log))
  r:news {event = 'disabled', seat = 2}; run(r, 8)
  check(said(log) == 'a2_disabled cmd_disabled', 'its last words: ' .. said(log))
end
do -- helicopter
  local r, log = radio(); r:crew(crew(1, 2))
  r:news {event = 'moving'}; run(r, 6); r:news {event = 'air_on'}; run(r, 25); r:news {event = 'offroad'}; run(r, 25); r:news {event = 'air_lost'}; run(r, 20); r:news {event = 'moving'}; run(r, 6)
  check(said(log):match('^a1_moving air_air_on cmd_copy air_offroad.* air_air_lost.* a1_moving$'), 'Air One reports while it sees the suspect: ' .. said(log))
end

-- missing clips
do
  local few = {}
  for _, n in ipairs(names) do if not n:match('^a3') and not n:match('^cmd') then few[#few + 1] = n end end
  local r, log = radio(few); r:crew(crew(1, 2, 3))
  check(not r:news {event = 'stuck', seat = 3}, 'no clip for Alpha Three')
  r:news {event = 'arrest', seat = 1}; run(r, 10)
  check(said(log) == 'a1_arrest', 'no wrong callsign and no Command: ' .. said(log))
  local n, l2 = radio({}); n:news {event = 'arrest'}; n:order('box', 1); run(n, 5); check(#l2 == 0, 'no clips at all')
  local old = V.new({'o1_start_1', 'd_caught_1'}, function() end); check(old.count == 0, 'the old clips are not used')
end

-- what goes first, what is dropped
do
  local r, log = radio(); r:crew(crew(1, 2, 3, 4))
  r:news {event = 'give_way', seat = 4}; run(r, 0.1)
  r:news {event = 'passed', seat = 2}; r:news {event = 'cutoff', seat = 3}; r:news {event = 'spikes_hit', seat = 1}; run(r, 15)
  check(log[1].name:match('a4_give_way') and log[2].name:match('a1_spikes_hit'), 'important news goes first but does not cut anybody off: ' .. said(log))
  for i = 2, #log do check(log[i].from >= log[i - 1].till, 'two at once') end
end
do
  local r, log = radio(); r:crew(crew(1, 2, 3))
  r:news {event = 'joining', seat = 3}; run(r, 0.1)
  r:news {event = 'stopped', seat = 1}; r:news {event = 'moving', seat = 1}; run(r, 10)
  check(not has(log, 'stopped') and has(log, 'moving'), 'news that is no longer true is dropped: ' .. said(log))
  r:news {event = 'visual_lost', seat = 1}; r:news {event = 'arrest', seat = 1}; run(r, 20)
  check(has(log, 'a1_arrest cmd_arrest$'), 'the arrest ends everything: ' .. said(log))
end
do
  local r, log = radio(); r:crew(crew(1, 2, 3))
  for _ = 1, 10 do r:news {event = 'stuck', seat = 2} end
  run(r, 5); r:news {event = 'stuck', seat = 2}; run(r, 5)
  local _, n = said(log):gsub('a2_stuck', ''); check(n == 1, 'said once')
  r:news {event = 'stuck', seat = 3}; r:quiet(); run(r, 5); local _, m = said(log):gsub('a3_stuck', ''); check(m == 0, 'quiet')
  local last = {}
  for _ = 1, 6 do local before = #log; r:news {event = 'fell_back', seat = 2}; run(r, 30); last[#last + 1] = log[before + 1].name end
  for i = 2, #last do check(last[i] ~= last[i - 1], 'the same clip twice in a row') end
end

-- the player's orders: every one, to everybody who can get it
do
  for name, o in pairs(V.ORDERS) do
    for _, to in ipairs {1, 2, 'all', 'air'} do
      local r, log = radio(); r:crew(crew(1, 2, 5, 6))
      local can = o.air == 'only' or to ~= 'air' or o.air
      check(r:order(name, to) == (can and true or false), 'order ' .. name .. ' to ' .. to)
      run(r, 14)
      local want = o.air == 'only' and '^cmd_order_air_air air_enroute$' or to == 'air' and '^cmd_order_' .. name .. '_air air_ack$' or to == 1 and '^cmd_order_' .. name .. '_a1 a1_ack$'
        or to == 2 and '^cmd_order_' .. name .. '_b1 b1_ack$' or '^cmd_order_' .. name .. '_all a1_ack b1_ack$'
      if can then check(said(log):match(want), 'order ' .. name .. ' to ' .. to .. ': ' .. said(log)) end
    end
  end
  local r, log = radio(); r:crew(crew(2, 3))
  check(not r:order('box', 2), 'no Bravo there'); check(not r:order('dance', 1), 'no such order')
  r:order('roadblock', 1); r:order('spikes', 1); run(r, 9)
  check(said(log) == 'cmd_order_spikes_alpha a2_ack', 'the newer order counts, and the one who leads answers: ' .. said(log))
end

-- old messages without an event, as the mod says them today
do
  for text, want in pairs {
    ['Box it in'] = 'box', ['Going for a PIT'] = 'pit', ['PIT worked, close in'] = 'pit_worked', ['PIT did not work'] = 'pit_failed', ['It stopped, pin it'] = 'stopped', ['It is moving again'] = 'moving',
    ['It is getting away, catch up'] = 'catch_up', ['Box closed, slow it down'] = 'box_closed', ['It broke out of the box'] = 'box_broken', ['Suspect in custody'] = 'arrest',
    ['Alpha 2 is stuck, carry on without it'] = 'stuck', ['Alpha 2 is back'] = 'back', ['Bravo 1 is out. Dispatch, send another unit'] = 'disabled', ['Bravo 1 is joining the chase in a pickup'] = 'joining',
    ['Alpha 3 can not follow there, there is a wall. Going round'] = 'around', ['Alpha 3 goes round the other way'] = 'other_way', ['Alpha 3 cuts you off'] = 'cutoff', ['Alpha 3 blocks the road'] = 'block',
    ['Alpha 1 and Alpha 2 set up a roadblock 300 m ahead'] = 'roadblock_set', ['Alpha 1 put out spikes 300 m ahead'] = 'spikes_set', ['Spikes worked, it has 2 flat tyres'] = 'spikes_hit', ['It got round the spikes'] = 'spikes_missed',
    ['It got past the roadblock'] = 'roadblock_passed', ['Alpha 1 got past, Alpha 2 kept it busy'] = 'passed', ['Alpha 1 takes the left, Alpha 2 the right. Whoever gets a gap goes'] = 'squeeze',
    ['Alpha 1 comes in from the side'] = 'side_go', ['Lost sight of you. Spread out and search'] = 'visual_lost', ['Heat is up to level 3: Pursuit'] = 'heat_up', ['Alpha 4 fell too far back. Dispatch, get somebody ahead of it'] = 'fell_back',
  } do check(V.eventOf(text) == want, text .. ' -> ' .. tostring(V.eventOf(text))) end
  check(V.seatOf('Alpha 3 is stuck') == 3 and V.seatOf('Bravo 2 is back') == 6 and V.seatOf('Box it in') == nil and V.seatOf('Alpha 12 x') == nil, 'seats from the text')
  local r, log = radio(); r:hear('Bravo 2 is stuck, carry on without it'); run(r, 8)
  check(said(log) == 'b2_stuck b1_ack', 'text only: ' .. said(log))
end

-- every event has a clip for every voice that may have to say it
do
  local r = radio()
  for name, e in pairs(V.EVENTS) do
    local event = e.clip or name
    if e.by == 'seat' then for _, who in ipairs {'a1', 'a2', 'a3', 'a4', 'b1', 'b2', 'b3', 'b4'} do check(r:has(who, event), who .. ' ' .. event) end
    elseif e.by == 'lead' then check(r:has('a1', event) and r:has('b1', event), 'lead ' .. event)
      if e.relay then check(r:has('cmd', 'order_' .. e.relay .. '_alpha') and r:has('cmd', 'order_' .. e.relay .. '_bravo'), 'relay ' .. event) end
    else check(r:has(e.by, event), e.by .. ' ' .. event) end
    if e.air then check(r:has('air', event), 'air ' .. event) end
    if e.answer then check(r:has('cmd', e.answer), 'answer ' .. e.answer) end
  end
  for event in ('pursuit visual_lost visual_back catch_up box box_closed box_broken ram pit pit_worked pit_failed squeeze passed cutoff block other_way around stuck back disabled joining ahead fell_back give_way roadblock_set spikes_set roadblock_passed spikes_hit spikes_missed strip_clear side_go rolling_start rolling_closed funnel_start stopped moving arrest heat_up heat_down limping offroad air_on air_visual air_lost escaped'):gmatch('%S+') do
    check(V.EVENTS[event], 'event of the contract: ' .. event)
  end
end

-- two speakers for Command, the leaders and the helicopter: one of them all through a chase, the other one in the next
do
  local r, log = radio()
  local first, second = {}, {}
  for chase = 1, 6 do
    r:crew(crew(1, 2, 3, 5, 6, 7))
    local from, on = #log + 1, {}
    r:news {event = 'air_on'} run(r, 12)
    for _, e in ipairs {'pursuit', 'box', 'stopped', 'heat_up', 'roadblock_set', 'moving', 'spikes_hit', 'visual_lost', 'offroad'} do for _, seat in ipairs {1, 5} do r:news {event = e, seat = seat} run(r, 12) end end
    for i = from, #log do
      local who, b = log[i].name:match('^(%a+%d?)_.-(b?)$')
      if who == 'cmd' or who == 'air' or who == 'a1' or who == 'b1' then
        check(on[who] == nil or on[who] == b, 'another voice in the middle of a chase: ' .. log[i].name)
        on[who] = b
      else check(b == '', 'members have one voice: ' .. log[i].name) end
    end
    for who, b in pairs(on) do
      check(first[who] ~= b, who .. ' has the other voice in the next chase')
      first[who], second[who .. b] = b, true
    end
    r:reset()
  end
  for who, b in pairs(first) do check(second[who] and second[who .. 'b'] or who == 'air', who .. ': only one voice was heard') end
  check(first.cmd and first.a1 and first.b1 and first.air, 'all of them spoke')
  check(r.sets[2].air and r.duty.air, 'the helicopter has two as well')
  -- and how often the same recording comes again
  local versions, events = 0, 0
  for _, set in ipairs(r.sets) do for _, mine in pairs(set) do for _, list in pairs(mine) do versions, events = versions + #list, events + 1 end end end
  print(string.format('%d recordings, %.1f versions of every line on average', #names, versions / events))
  local some = V.new({'cmd_copy_1', 'cmd_copy_1b', 'cmd_disabled_1', 'a1_ack_1'}, function() return 1 end)
  check(some:has('cmd', 'disabled'), 'what only one of the two has is said all the same') some:reset() check(some:has('cmd', 'disabled'), 'in every chase')
end

-- the first word of a chase is Command's and neutral; "failed to stop" is said when that is true; a report sends them to search
do
  local r, log = radio(); r:news({event = 'chase_on'}); run(r, 6)
  check(said(log):find('^cmd_pursuit') and not said(log):find('[ab]%d_pursuit'), 'a chase begins: ' .. said(log))
  r, log = radio(); r:news({event = 'report'}); run(r, 6)
  check(said(log):find('^cmd_order_search_all'), 'a report: ' .. said(log))
end

-- a long, very busy chase: far more news than fits
do
  local list = {}
  for event, e in pairs(V.EVENTS) do if e.ends ~= 'all' then list[#list + 1] = event end end
  table.sort(list)
  local worst, total, count, waited = 0, 0, 0, 0
  for round = 1, 10 do
    local r, log = radio(); r:crew(crew(1, 2, 3, 5, 6, 7))
    local seats = {1, 2, 3, 5, 6, 7}
    for _ = 1, 600 * 10 do
      if math.random() < 0.05 then r:news {event = list[math.random(#list)], seat = math.random() < 0.7 and seats[math.random(6)] or nil} end
      r:update(0.1)
    end
    local talk = 0
    for i, l in ipairs(log) do
      talk = talk + l.till - l.from
      check(i == 1 or l.from >= log[i - 1].till, 'overlap')
      check(not l.name:match('^[ab]4'), 'a car that is not there speaks')
    end
    worst, total, count = math.max(worst, talk / 600), total + talk / 600, count + #log
  end
  print(string.format('busy chase, a message every 2 s: radio in use %.0f %% on average, %.0f %% at most, %.1f clips a minute', total * 10, worst * 100, count / 100))
  check(worst < 0.42, 'too much talk')
end

if show then
  local r, log = radio(); r:crew(crew(1, 2, 3, 5, 6))
  local plot = {{1, 'pursuit', 1}, {9, 'catch_up'}, {17, 'joining', 5}, {28, 'air_on'}, {40, 'box', nil, {[2] = 'front', [3] = 'right'}}, {54, 'box_closed'}, {60, 'box_broken'}, {68, 'pit', 2}, {74, 'pit_failed', 2}, {84, 'roadblock_set', 6},
    {95, 'roadblock_passed'}, {104, 'disabled', 3}, {118, 'spikes_set', 5}, {128, 'spikes_hit', 5}, {131, 'strip_clear', 5}, {142, 'limping'}, {150, 'pit', 1}, {156, 'pit_worked', 1}, {160, 'stopped'}, {170, 'arrest', 1}}
  local k = 1
  for i = 1, 185 * 30 do
    if plot[k] and i / 30 >= plot[k][1] then r:news {event = plot[k][2], seat = plot[k][3], spots = plot[k][4]}; k = k + 1 end
    if i == 80 * 30 then r:order('roadblock', 2) end
    r:update(1 / 30)
  end
  for _, l in ipairs(log) do print(string.format('%5.1f s  %s', l.from, words[l.name])) end
end
print(string.format('%d checks passed, %d failed', good, bad))
if bad > 0 then error('voices_test failed', 0) end
