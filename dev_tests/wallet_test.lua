-- The purse: dollars in the career, points in freeplay. Run: python dev_tests/run_lua.py dev_tests/wallet_test.lua
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local wallet = require('wallet')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
check(wallet.text(1250) == '$1,250' and wallet.text(-350) == '-$350' and wallet.text(0) == '$0' and wallet.text(1234567, true) == '+$1,234,567' and wallet.unit() == nil, 'dollars')
local w = wallet.new()
check(w.money == wallet.START and not wallet.pay(w, 1e6) and w.money == wallet.START and wallet.has(w, 1500) and not wallet.has(w, 1501), 'career: never more than there is')
w.money = 100
check(wallet.fine(w, 5) == 50 and wallet.ticket(w, 400) == 100 and w.money == 0 and wallet.most(w, 60) == 0, 'career: a fine takes what there is')
wallet.points = true
check(wallet.text(1250) == '1,250 pts' and wallet.text(-350) == '-350 pts' and wallet.text(-0.2) == '0 pts' and wallet.text(80, true) == '+80 pts' and wallet.unit() == 'points', 'points')
w = wallet.play(wallet.new())
check(w.money == 0 and wallet.has(w, 1e9) and wallet.most(w, 700) == 700, 'freeplay: 0 at the start, nothing refused')
check(wallet.pay(w, 250, 'spentRepairs') and w.money == -250, 'a repair: -250')
check(wallet.chase(w, 'busted', 3, 60) == -500 and w.money == -750, 'busted at heat 3: 500 less, in full')
check(wallet.ticket(w, 400) == 400 and w.money == -1150, 'a fine of 400')
check(wallet.chase(w, 'escaped', 3, 60) == 570 and w.money == -580, 'away at heat 3: +570')
wallet.earn(w, 1000) check(w.money == 420, 'and up again')
local R = dofile('policecommand/lua/ge/extensions/beamforspeed/rulebook.lua')
R.mode = 'freeplay'
check(R.words('Won. +$1250') == 'Won. +1,250 pts' and R.words('It pays $1,250, -$30') == 'It pays 1,250 pts, -30 pts', 'words of others: dollars become points')
R.mode = 'career' check(R.words('$5') == '$5', 'not in the career')
print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
