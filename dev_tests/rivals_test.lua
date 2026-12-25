-- The ten rivals: who can be raced when, and what it pays.  python dev_tests/run_lua.py dev_tests/rivals_test.lua
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local rivals, wallet, raceRules = require('rivals'), require('wallet'), require('raceRules')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local function facts(m, c) return {name = m .. ' ' .. c, picture = m .. '.jpg'} end

local seen, ordered, kinds = {}, true, true
for i, p in ipairs(rivals.LIST) do
  local q = rivals.LIST[i + 1]
  if seen[p.id] or p.n ~= 11 - i or q and (q.stake <= p.stake or q.races <= p.races or q.heat < p.heat or q.skill <= p.skill or q.worth <= p.worth) then ordered = false end
  seen[p.id] = true
  if not raceRules.KINDS[p.kind] or p.kind == 'outrun' then kinds = false end
  if #p.text > 80 or #p.line > 36 then check(false, 'too long: ' .. p.id) end
end
check(#rivals.LIST == 10 and ordered, 'ten rivals, each one harder and worth more than the one before')
check(kinds, 'every one races a kind of race that exists')

local purse = wallet.new({money = 500})
local r = rivals.new(purse.rivals)
local have = {money = 500, heat = 1}
local ok, why = rivals.can(r, 'quill', have) check(not ok and why == 'Win 2 more street races', 'the first: ' .. tostring(why))
rivals.streetWin(r) ok, why = rivals.can(r, 'quill', have) check(why == 'Win 1 more street race', why)
rivals.streetWin(r) ok, why = rivals.can(r, 'quill', have) check(why == 'Reach heat 2 first', why)
have.heat = 3 ok, why = rivals.can(r, 'quill', have) check(why == '$100 more needed', why)
have.money = 700 check(rivals.can(r, 'quill', have) == true, 'then the race is on')
ok, why = rivals.can(r, 'kade', have) check(not ok and why == 'Beat number 2 first', 'nobody can be skipped: ' .. why)
check(rivals.can(r, 'nobody', have) == false, 'an unknown one')

local got = rivals.over(r, 'quill', 'off', true) check(got.money == 0 and not rivals.beaten(r, 'quill'), 'broken off: nothing happens')
got = rivals.over(r, 'quill', 'lost', true) check(got.money == -600 and not rivals.beaten(r, 'quill') and rivals.next(r).id == 'quill', 'lost: the stake is gone, the rival stays')
got = rivals.over(r, 'quill', 'won', true) check(got.money == 600 and got.first and got.car.id == 'quill' and rivals.next(r).id == 'dutch', 'won: the stake and the car')
got = rivals.over(r, 'quill', 'won', true) check(got.money == 150 and not got.car and not got.first, 'again: a small stake and no second car')

local again = rivals.new(wallet.new(wallet.data(purse)).rivals)
check(rivals.beaten(again, 'quill') and again.saved.wins == 2 and again.saved.tried.quill == 1, 'it is all saved with the money')
local broken = rivals.new({beaten = {quill = 'x', ghost = 3, dutch = -1}, wins = 'many'})
check(rivals.left(broken) == 10 and broken.saved.wins == 0, 'a damaged save does no harm')

for i, p in ipairs(rivals.LIST) do
  if not rivals.beaten(r, p.id) then
    r.saved.wins = p.races
    if not rivals.can(r, p.id, {money = p.stake, heat = p.heat}) then check(false, p.id .. ' cannot be raced') end
    got = rivals.over(r, p.id, 'won', i ~= 5)
    if i == 5 then check(got.sold and got.money == p.stake + p.worth / 2 and not got.car, 'no room in the garage: money for the car') end
  end
end
check(got.last and not rivals.next(r), 'after the tenth there is nobody left')
local page = rivals.page(r, have, facts) check(page.at == 10 and page.sub:find('all'), 'and the page says so')

r = rivals.new({beaten = {quill = 1}, wins = 3})
page = rivals.page(r, {money = 5000, heat = 3}, facts)
check(page.at == 2 and #page.cards == 10 and page.cards[1].dim and page.cards[2].bars[1][3] == '3 of 4' and page.cards[2].actions[1].off == 'Win 1 more street race' and page.cards[3].lock == 'Beat number 9 first', 'the page opens at the one whose turn it is')
r.saved.wins = 9
check(not rivals.page(r, {money = 5000, heat = 3}, facts).cards[2].actions[1].off and rivals.page(r, {money = 5000, heat = 3}, facts, 'Not in a chase').cards[2].actions[1].off == 'Not in a chase', 'the button is open, and closed while something else goes on')
check(rivals.can(rivals.new(), 'quill', {free = true}) == true, 'freeplay asks for nothing')
check(rivals.money(25000) == '25,000' and rivals.money(600) == '600', 'money')
print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
