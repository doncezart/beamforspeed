-- Police radio: decides who says what, and plays one clip at a time.
-- Chain of command: Command orders a team, its leader directs the members, the members report, the other side answers "Copy".
-- Clip names: <who>_<event>_<n>. who = cmd (Command), a1..a4 (Alpha), b1..b4 (Bravo), air (Air One). Written by voice_lines/make_clips.py.
-- Command, both leaders and the helicopter have two speakers each: a b behind the number is the second one. Who is on duty changes with every chase.
-- A clip that does not exist is never replaced by another car's: a wrong callsign is worse than silence.
-- No game calls in here: what plays a clip is handed in.
--
-- How to use it:
--   radio = voices.new(names, play)     names: clip names without folder and extension. play(name) starts a clip, returns its length in seconds
--   radio:crew(units)                   any time before news(): who is there and who leads (u.seat, u.team, u.lead, u.out, u.gone)
--   radio:news(entry)                   one entry of team.events {text, event, seat, team}; without event the text is read instead.
--                                       entry.spots = {[seat] = 'front'|'rear'|'left'|'right'} lets the leader hand out the places after 'box'
--   radio:order(name, to)               the player gives an order, see M.ORDERS. to = 1 | 2 (team), 'air', or nil for everybody
--   radio:update(dt)                    every frame. Returns the clip it started, if any
--   radio:quiet()                       forget what is waiting. radio:reset() for a new chase

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local PAUSE = 0.35           -- s of silence between two transmissions
local ANSWER_PAUSE = 0.15    -- s before an answer
local SHARE = 0.38           -- the most of the time the radio may be busy (it ends up a little above this, at about 40 %)
local MEMORY = 30            -- s over which that is measured
local WAITING = 6            -- lines waiting at most
local SAME_NEWS = 10         -- s before the same car says the same thing again
local SAME_EVENT = 4         -- s before another car says it too, if it is not important
local IMPORTANT = 8          -- from here on it may be said even when the radio was busy

-- by: who says it. 'seat' = the car it is about (the leader when nobody is named), 'lead' = an order by the team leader, 'cmd', 'air'
-- weight: what goes first. life: s until it is old news. answer: what the other side says to it, 'copy' or a clip of its own
-- ends: news that is no longer true once this happens. air: the helicopter reports it when it can see the suspect
-- relay: order Command gives instead when the leader's voice is not there
local EVENTS = {
  pursuit          = {by = 'seat', weight = 9, life = 6, answer = 'pursuit', sure = true},
  visual_lost      = {by = 'seat', weight = 7, life = 5, answer = 'search_units', sure = true, ends = {'visual_back', 'stopped', 'moving', 'box', 'box_closed', 'pit', 'ram', 'catch_up'}},
  search_units     = {by = 'cmd', weight = 5, life = 6},
  visual_back      = {by = 'seat', weight = 8, life = 5, answer = 'copy', air = true, ends = {'visual_lost', 'air_lost', 'search_units'}},
  catch_up         = {by = 'lead', weight = 4, life = 4, relay = 'pursue', ends = {'box', 'box_closed'}},
  box              = {by = 'lead', weight = 5, life = 4, answer = 'copy', relay = 'box', ends = {'catch_up'}},
  box_closed       = {by = 'seat', weight = 6, life = 3, ends = {'box', 'box_broken'}},
  box_broken       = {by = 'seat', weight = 7, life = 4, air = true, ends = {'box', 'box_closed'}},
  ram              = {by = 'seat', weight = 5, life = 3},
  pit              = {by = 'seat', weight = 6, life = 3, answer = 'pit_go', sure = true},
  pit_strike       = {by = 'seat', weight = 8, life = 0.6, ends = {'pit'}},
  pit_worked       = {by = 'seat', weight = 8, life = 4, ends = {'pit', 'pit_failed', 'pit_strike'}},
  pit_failed       = {by = 'seat', weight = 6, life = 4, ends = {'pit', 'pit_strike'}},
  squeeze          = {by = 'lead', weight = 4, life = 4},
  passed           = {by = 'seat', weight = 4, life = 3},
  cutoff           = {by = 'seat', weight = 4, life = 5, answer = 'copy'},
  block            = {by = 'seat', weight = 4, life = 4},
  other_way        = {by = 'seat', weight = 4, life = 5, answer = 'copy'},
  around           = {by = 'seat', weight = 3, life = 5, answer = 'copy'},
  stuck            = {by = 'seat', weight = 5, life = 5, answer = 'copy', ends = {'back'}, own = true},
  back             = {by = 'seat', weight = 2, life = 4, ends = {'stuck'}, own = true},
  disabled         = {by = 'seat', weight = 7, life = 6, answer = 'disabled', out = true, ends = {'stuck', 'back', 'joining'}, own = true},
  joining          = {by = 'seat', weight = 4, life = 6, answer = 'copy'},
  ahead            = {by = 'seat', weight = 4, life = 5},
  fell_back        = {by = 'seat', weight = 4, life = 5, answer = 'copy'},
  give_way         = {by = 'seat', weight = 2, life = 2.5},
  roadblock_set    = {by = 'seat', weight = 6, life = 5, answer = 'roadblock_set'},
  spikes_set       = {by = 'seat', weight = 6, life = 5, answer = 'spikes_set'},
  roadblock_passed = {by = 'seat', weight = 7, life = 4, air = true, ends = {'roadblock_set', 'ahead', 'block'}},
  spikes_hit       = {by = 'seat', weight = 8, life = 5, answer = 'spikes_hit', air = true, ends = {'spikes_set', 'spikes_missed'}},
  spikes_missed    = {by = 'seat', weight = 6, life = 4, air = true, ends = {'spikes_set'}},
  strip_clear      = {by = 'seat', weight = 5, life = 4},
  side_go          = {by = 'seat', weight = 4, life = 3},
  rolling_start    = {by = 'lead', weight = 5, life = 5, answer = 'copy', relay = 'rolling'},
  rolling_closed   = {by = 'seat', weight = 6, life = 4, ends = {'rolling_start'}},
  funnel_start     = {by = 'cmd', weight = 5, life = 6, answer = 'copy'},
  stopped          = {by = 'seat', weight = 8, life = 4, air = true, ends = {'moving', 'box', 'catch_up', 'pit', 'ram', 'squeeze', 'box_broken', 'box_closed'}},
  suspect_stuck    = {by = 'seat', weight = 8, life = 4, air = true, ends = {'moving', 'box', 'catch_up', 'pit', 'ram', 'squeeze', 'box_broken', 'box_closed'}},
  crashed          = {by = 'seat', weight = 6, life = 6, out = true, ends = {'stuck', 'back', 'joining'}, own = true}, -- far behind, on its own
  knocked          = {by = 'seat', weight = 7, life = 6, answer = 'disabled', out = true, ends = {'stuck', 'back', 'joining'}, own = true},
  moving           = {by = 'seat', weight = 8, life = 4, air = true, ends = {'stopped', 'suspect_stuck', 'box_closed'}},
  arrest           = {by = 'seat', weight = 10, life = 12, answer = 'arrest', sure = true, ends = 'all'},
  heat_up          = {by = 'cmd', weight = 6, life = 8, ends = {'heat_down'}},
  heat_down        = {by = 'cmd', weight = 3, life = 8, ends = {'heat_up'}},
  limping          = {by = 'seat', weight = 6, life = 6, air = true},
  offroad          = {by = 'seat', weight = 5, life = 4, air = true},
  air_on           = {by = 'air', weight = 7, life = 6, answer = 'copy'},
  air_visual       = {by = 'air', weight = 6, life = 5, ends = {'air_lost'}},
  air_lost         = {by = 'air', weight = 6, life = 5, ends = {'air_visual'}},
  air_off          = {by = 'air', weight = 5, life = 6},
  escaped          = {by = 'cmd', weight = 10, life = 12, ends = 'all'},
  -- clip: the recording it uses. The chase begins: nobody has asked him to stop yet, so nobody says that he did not. 'pursuit' says that, once it is true
  chase_on         = {by = 'cmd', clip = 'pursuit', weight = 9, life = 8, answer = 'copy'},
  report           = {by = 'cmd', clip = 'order_search_all', weight = 7, life = 6, answer = 'copy'}, -- somebody has reported him: search there
}
M.EVENTS = EVENTS

-- What the player can order. text: for a button. air = also for the helicopter, 'only' = only for it
M.ORDERS = {
  box = {text = 'Box it in'}, pit_ok = {text = 'PIT allowed'}, pit_no = {text = 'No PIT'},
  roadblock = {text = 'Roadblock ahead'}, rolling = {text = 'Rolling roadblock'}, spikes = {text = 'Spikes ahead'},
  fall_back = {text = 'Fall back'}, hold = {text = 'Hold position', air = true}, search = {text = 'Search the area', air = true},
  pursue = {text = 'Continue the pursuit', air = true}, air = {text = 'Air support to me', air = 'only'}, stand_down = {text = 'Stand down', air = true},
}

-- For messages without an event: words in the text -> event. The first match counts.
local WORDS = {
  {'custody', 'arrest'}, {'PIT worked', 'pit_worked'}, {'PIT did not work', 'pit_failed'}, {'PIT', 'pit'},
  {'uspect is stuck', 'suspect_stuck'}, {'crew is out', 'knocked'}, {' is out', 'disabled'}, {'is stuck', 'stuck'}, {'is back', 'back'}, {'is joining', 'joining'}, {'waiting up ahead', 'ahead'},
  {'fell too far back', 'fell_back'}, {'put out spikes', 'spikes_set'}, {'set up a roadblock', 'roadblock_set'}, {'past the roadblock', 'roadblock_passed'},
  {'Spikes worked', 'spikes_hit'}, {'round the spikes', 'spikes_missed'}, {'broke out', 'box_broken'}, {'Box closed', 'box_closed'},
  {'Box it in', 'box'}, {'Bump it', 'ram'}, {'getting away', 'catch_up'}, {'stopped, pin', 'stopped'}, {'moving again', 'moving'}, {'driving off', 'moving'},
  {'Whoever gets a gap', 'squeeze'}, {'got past,', 'passed'}, {'blocks the road', 'block'}, {'Going round', 'around'}, {'round the other way', 'other_way'},
  {'cuts', 'cutoff'}, {'from the side', 'side_go'}, {'Lost sight', 'visual_lost'}, {'Heat is up', 'heat_up'}, {'Heat is down', 'heat_down'},
}

function M.eventOf(text)
  for _, w in ipairs(WORDS) do if text:find(w[1], 1, true) then return w[2], EVENTS[w[2]].weight end end
end

-- 'Bravo 2 is stuck' -> 6
function M.seatOf(text)
  local team, n = text:match('(%a+) ([1-4])%f[%D]') -- Charlie has no voices: see Voices:news
  if team == 'Alpha' then return tonumber(n) elseif team == 'Bravo' then return 4 + tonumber(n) end
end

local function whoIs(seat) return (seat > 4 and 'b' .. seat - 4 or 'a' .. seat) end
local function teamOf(seat) return seat > 4 and 2 or 1 end

local LIKE = {crashed = 'fell_back', suspect_stuck = 'stopped', knocked = 'disabled', search_units = 'order_search_all'}

local LEADER_SAYS = {roadblock_set = true, spikes_set = true, spikes_hit = true, spikes_missed = true, strip_clear = true, roadblock_passed = true}

local TWICE = {'cmd', 'a1', 'b1', 'air'}

local Voices = {}
Voices.__index = Voices

function M.new(names, play, random)
  local v = setmetatable({clips = {}, sets = {{}, {}}, count = 0, play = play, random = random or math.random, time = 0, heard = {}, said = {}}, Voices)
  for _, name in ipairs(names) do
    local who, event, n, second = name:match('^(%a+%d?)_([%w_]+)_(%d+)(b?)$')
    if who == 'cmd' or who == 'air' or who and who:match('^[ab][1-4]$') then
      local set = v.sets[second == 'b' and 2 or 1]
      local mine = set[who] or {}
      set[who] = mine
      mine[event] = mine[event] or {}
      table.insert(mine[event], {name = name, words = event .. n})
      v.count = v.count + 1
    end
  end
  for _, set in ipairs(v.sets) do
    for _, mine in pairs(set) do -- not recorded yet: the nearest thing there is
      for event, like in pairs(LIKE) do if not mine[event] then mine[event] = mine[like] end end
    end
  end
  for who, mine in pairs(v.sets[2]) do -- what the second one never said the first one says
    for event, list in pairs(v.sets[1][who] or {}) do if not mine[event] then mine[event] = list end end
  end
  v.duty = {}
  v:reset()
  return v
end

function Voices:reset()
  self.queue, self.news_, self.lastEvent = {}, {}, {}
  self.answer, self.quietAt, self.busy, self.speaking = nil, math.max(self.quietAt or 0, self.time), self.busy or 0, nil
  self.here, self.leads, self.known, self.airSees = {}, {1, 5}, false, false
  for who, mine in pairs(self.sets[1]) do self.clips[who] = mine end
  for _, who in ipairs(TWICE) do
    if self.sets[2][who] then -- whoever had the last chase off
      self.duty[who] = self.sets[1][who] and 3 - (self.duty[who] or self.random(2)) or 2
      self.clips[who] = self.sets[self.duty[who]][who]
    end
  end
end

function Voices:quiet() self.queue, self.answer = {}, nil end

-- who is there, and who leads
function Voices:crew(units)
  self.known = true
  for seat = 1, 8 do self.here[seat] = nil end
  local a, b
  for _, u in ipairs(units) do
    local seat = u.seat
    if seat and seat >= 1 and seat <= 8 and not (u.out or u.gone) then
      self.here[seat] = true
      if seat > 4 then if not b or seat < b then b = seat end elseif not a or seat < a then a = seat end
    end
  end
  self.leads[1], self.leads[2] = a, b               -- the lowest seat leads, unless somebody else was made leader
  for _, u in ipairs(units) do if u.lead and u.seat and self.here[u.seat] and not (u.out or u.gone) then self.leads[teamOf(u.seat)] = u.seat end end
end

function Voices:has(who, event) return who and self.clips[who] and self.clips[who][event] and true or false end

-- the version that was not heard for the longest time, from this voice or in the same words from another
function Voices:pick(who, event)
  local best, bestAt
  for _, c in ipairs(self.clips[who] and self.clips[who][event] or {}) do
    local at = math.max(self.heard[c.name] or -999, (self.said[c.words] or -999) - 0.5) + self.random() * 0.4
    if not best or at < bestAt then best, bestAt = c, at end
  end
  return best
end

---------------------------------------------------------------------------------------------------
-- Who says it
---------------------------------------------------------------------------------------------------

-- the team a message is about. A team that is no longer there can not be asked
function Voices:teamFor(line)
  local team = line.team or line.seat and teamOf(line.seat) or 1
  if not self.leads[team] and not line.seat then team = 3 - team end
  return team
end

-- -> who, clip event, or nil when nobody can say it. Asked at the moment it is spoken, so a car that is out by then stays silent.
function Voices:speaker(line)
  local e, event = EVENTS[line.event], EVENTS[line.event].clip or line.event
  if e.by == 'cmd' then return self:has('cmd', event) and 'cmd', event end
  if e.by == 'air' then return self:has('air', event) and 'air', event end
  -- the helicopter has the better view of the suspect, the drivers have their hands full
  if e.air and self.airSees and not line.seat and self:has('air', event) then return 'air', event end
  local team = self:teamFor(line)
  local lead = self.leads[team]
  if e.by == 'lead' then
    if not lead then return end
    if self:has(whoIs(lead), event) then return whoIs(lead), event end
    -- a member who took over does not have the leader's orders recorded: Command gives them
    local relay = e.relay and 'order_' .. e.relay .. '_' .. (team == 1 and 'alpha' or 'bravo')
    if relay and self:has('cmd', relay) then return 'cmd', relay end
    return
  end
  local seat = line.seat or lead
  if not seat or self.known and not self.here[seat] and not e.out then return end
  if self:has(whoIs(seat), event) then return whoIs(seat), event end
end

-- somebody of the team who is not its leader: -> 'a3', or nil when the leader is alone
function Voices:member(team)
  local first, count = team == 1 and 1 or 5, 0
  for seat = first, first + 3 do if (self.here[seat] or not self.known) and seat ~= self.leads[team] and self:has(whoIs(seat), 'ack') then count = count + 1 end end
  if count == 0 then return end
  local n = self.random(count)
  for seat = first, first + 3 do
    if (self.here[seat] or not self.known) and seat ~= self.leads[team] and self:has(whoIs(seat), 'ack') then
      n = n - 1
      if n == 0 then return whoIs(seat) end
    end
  end
end

-- what is answered to a line that was just spoken, and by whom
function Voices:answerTo(line, who)
  local e = EVENTS[line.event]
  if line.order then
    if line.to == 'air' then return 'air', line.order == 'air' and self:has('air', 'enroute') and 'enroute' or 'ack' end
    local lead = self.leads[line.to or 1] or not line.to and self.leads[2]
    return lead and whoIs(lead), 'ack'
  end
  if not e.answer then return end
  local team = self:teamFor(line)
  local lead = self.leads[team] and whoIs(self.leads[team])
  if e.by == 'lead' then
    if who == 'cmd' then return lead, 'ack' end     -- Command passed it on, the one who leads now confirms
    return self:member(team), 'ack'
  end
  if who == 'cmd' then return lead, 'ack' end
  -- a member reports to the leader, a leader and the helicopter to Command. Big news always goes to the top
  local small = e.answer == 'copy' or e.answer == 'pit_go'
  if small and who ~= 'air' and lead and who ~= lead then
    local how = e.answer == 'pit_go' and 'pit_go' or 'ack'
    if self:has(lead, how) then return lead, how end
    if how == 'ack' then return end
  end
  return 'cmd', self:has('cmd', e.answer) and e.answer or 'copy'
end

---------------------------------------------------------------------------------------------------
-- What waits
---------------------------------------------------------------------------------------------------

-- news that is no longer true does not have to be said
function Voices:outdate(event, seat)
  local e = EVENTS[event]
  local ends = e.ends
  if not ends then return end
  for i = #self.queue, 1, -1 do
    local q = self.queue[i]
    local over = ends == 'all' and not q.order
    if type(ends) == 'table' and not q.order then for _, name in ipairs(ends) do over = over or q.event == name and (not e.own or q.seat == seat) end end
    if over then table.remove(self.queue, i) end
  end
  if ends == 'all' then self.answer = nil end
end

function Voices:add(line)
  self.queue[#self.queue + 1] = line
  if #self.queue > WAITING then
    local least = 1
    for i, q in ipairs(self.queue) do if q.weight < self.queue[least].weight then least = i end end
    table.remove(self.queue, least)
  end
end

-- entry: {event, text, seat, team, spots}. Returns true when it was put in line
function Voices:news(entry)
  local event = EVENTS[entry.event] and entry.event or entry.text and M.eventOf(entry.text)
  if not event then return false end
  local e = EVENTS[event]
  local seat = entry.seat or entry.text and M.seatOf(entry.text)
  local team = entry.team or seat and teamOf(seat)
  if e.by == 'lead' or e.by == 'cmd' then seat = nil end
  if seat and seat > 8 then -- no recordings of the third team: what matters is said by a leader, the rest is only written
    if not LEADER_SAYS[event] then return false end
    seat, team = nil, 1
  elseif team == 3 then team = 1 end
  self:outdate(event, seat)
  if event == 'air_on' or event == 'air_visual' then self.airSees = true elseif event == 'air_lost' or event == 'air_off' then self.airSees = false end
  local key = event .. (seat or team or '')
  if self.time - (self.news_[key] or -99) < SAME_NEWS then return false end
  if event == 'search_units' and self.time - (self.lastEvent.visual_lost or -99) < 15 then return false end -- Command says just that when it answers
  if e.weight < 6 and self.time - (self.lastEvent[event] or -99) < SAME_EVENT then return false end
  local line = {event = event, seat = seat, team = team, weight = e.weight, till = self.time + e.life, spots = entry.spots}
  if not self:speaker(line) then return false end
  self.news_[key], self.lastEvent[event] = self.time, self.time
  self:add(line)
  return true
end

-- the old ways in: a text, or an event by name
function Voices:hear(text, seat) return self:news({text = text, seat = seat}) end
function Voices:say(event, _, seat) return self:news({event = event == 'start' and 'pursuit' or event, seat = seat}) end

-- An order from the player. Returns false when it makes no sense or there is no clip for it.
function Voices:order(name, to)
  local o = M.ORDERS[name]
  if not o then return false end
  if o.air == 'only' then to = 'air' end
  if to == 'all' then to = nil end
  if to == 'air' and not o.air or to ~= 'air' and to and not self.leads[to] then return false end
  local address = {}                                -- how the team is called: by its leader if that is number one, else as a team
  if to == 'air' then address[1] = 'air' elseif not to then address[1] = 'all'
  else
    local letter = to == 1 and 'a' or 'b'
    if whoIs(self.leads[to]) == letter .. '1' then address[1] = letter .. '1' end
    address[#address + 1] = to == 1 and 'alpha' or 'bravo'
  end
  for _, a in ipairs(address) do
    local event = 'order_' .. name .. '_' .. a
    if self:has('cmd', event) then
      for i = #self.queue, 1, -1 do                 -- a new order takes the place of one that was not even spoken yet
        local q = self.queue[i]
        if q.order and (q.to == to or not to) then table.remove(self.queue, i) end
      end
      self.queue[#self.queue + 1] = {event = event, order = name, to = to, weight = 20, till = self.time + 10}
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------------------------------
-- Talking
---------------------------------------------------------------------------------------------------

function Voices:start(clip, pause)
  self.heard[clip.name], self.said[clip.words], self.speaking = self.time, self.time, clip.name
  self.quietAt = self.time + (self.play(clip.name) or 0) + (pause or PAUSE)
  return clip.name
end

-- 'Alpha Two. Take the front. Alpha Three. Left side.'
function Voices:placesEvent(line, who)
  if not line.spots or who ~= 'a1' and who ~= 'b1' then return end
  local first, front, side, any = who == 'a1' and 0 or 4
  for n = 2, 4 do
    local spot = (not self.known or self.here[first + n]) and line.spots[first + n]
    if spot then
      any = any or n
      if spot == 'front' then front = n elseif spot ~= 'rear' then side = side or n end
    end
  end
  if not any then return end
  local event = front and side and 'spot_' .. front .. 'front_' .. side .. line.spots[first + side] or 'spot_' .. (front or any) .. line.spots[first + (front or any)]
  return self:has(who, event) and event
end

function Voices:update(dt)
  self.time = self.time + dt
  local talking = self.speaking and self.time < self.quietAt - PAUSE
  self.busy = self.busy + ((talking and 1 or 0) - self.busy) * math.min(1, dt / MEMORY)
  if self.time < self.quietAt then return end
  self.speaking = nil

  for i = #self.queue, 1, -1 do if self.time > self.queue[i].till then table.remove(self.queue, i) end end
  local best                                        -- the most important line, the older one of two equals
  for i, q in ipairs(self.queue) do if not best or q.weight > self.queue[best].weight then best = i end end
  local line = best and self.queue[best]

  local a = self.answer
  if a then
    self.answer = nil
    if self.time <= a.till and not (line and line.weight >= IMPORTANT and line.weight > a.weight) and (a.sure or self.busy < (a.weight >= 7 and SHARE or SHARE * 0.7)) then
      local clip = self:pick(a.who, a.event)
      if clip then
        self.answer = a.next
        if a.next then a.next.till = self.time + 8 end
        return self:start(clip, a.next and ANSWER_PAUSE)
      end
    end
  end

  if not line then return end
  -- small talk needs a quiet radio, important news only a radio that is not overfull, orders always go out
  local room = line.order and 1 or line.weight >= IMPORTANT and SHARE or SHARE * (0.35 + 0.06 * line.weight)
  if self.busy > room then return end
  table.remove(self.queue, best)
  local who, event
  if line.order then who, event = 'cmd', line.event else who, event = self:speaker(line) end
  local clip = who and self:pick(who, event)
  if not clip then return end
  local other, words = self:answerTo(line, who)
  if other and other ~= who and self:has(other, words) then
    self.answer = {who = other, event = words, till = self.time + 8, weight = line.weight, sure = line.order or EVENTS[line.event].sure}
  end
  if line.order and not line.to and self.leads[1] and self.leads[2] and self.answer then -- everybody was meant, so both teams answer
    self.answer.next = {who = whoIs(self.leads[2]), event = 'ack', weight = 5, sure = true}
  end
  local places = line.event == 'box' and self:placesEvent(line, who)
  if places then self.answer = {who = who, event = places, till = self.time + 8, weight = 6, sure = true, next = self.answer} end
  return self:start(clip, self.answer and ANSWER_PAUSE)
end

return M
