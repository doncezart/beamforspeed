-- What the police call a car, and the first line of a pursuit: lib/carwords.lua
local W = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/carwords.lua')
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print('FAILED ' .. what) else print('  ok    ' .. what) end end
for _, c in ipairs {{1, 1, 1, 'white'}, {.01, .01, .01, 'black'}, {.2, .2, .21, 'grey'}, {.55, .55, .56, 'silver'}, {.8, .05, .05, 'red'}, {.9, .4, .05, 'orange'}, {.95, .8, .1, 'yellow'}, {.1, .6, .15, 'green'},
  {.05, .2, .8, 'blue'}, {.02, .04, .2, 'dark blue'}, {.4, .1, .7, 'purple'}, {.95, .4, .7, 'pink'}, {.3, .17, .07, 'brown'}, {.8, .72, .55, 'beige'}, {.05, .7, .75, 'turquoise'}, {.25, .02, .03, 'dark red'}} do
  local got = W.colour(c[1], c[2], c[3]) check(got == c[4], c[4] .. ': ' .. tostring(got))
end
check(W.colour() == nil, 'no paint')
for _, c in ipairs {{'Coupe', 'Car', 320, 'sports coupe'}, {'Coupe', 'Car', 90, 'coupe'}, {'Sedan', 'Car', 400, 'saloon'}, {'Pickup', 'Truck', nil, 'pickup'}, {'Fifth Wheel Truck ', 'Truck', nil, 'truck'}, {nil, 'Car', nil, 'car'}, {nil, 'Truck', 300, 'truck'}, {'Wagon', 'Car', nil, 'estate'}} do
  local got = W.body(c[1], c[2], c[3]) check(got == c[4], tostring(c[1]) .. ' is a ' .. got)
end
local car = W.describe('white', 'sports coupe')
check(W.pursuit(car, 'Speeding: 156 in an 80 zone') == 'White sports coupe, 156 in an 80 zone, in pursuit', W.pursuit(car, 'Speeding: 156 in an 80 zone'))
for _, why in ipairs {'Hit a car', 'Ran a red light', 'Drove on the wrong side', 'Robbery: bank truck', 'They recognised your car', 'Hit a police car', 'Robbery', 'Known car'} do print('          ' .. W.pursuit(car, why)) end
check(W.pursuit(nil, nil) == 'Car, in pursuit', 'nothing known: ' .. W.pursuit())
print('          ' .. W.report(car, 'Hit a car', 'driver')) print('          ' .. W.report(nil, 'Speeding: 200 in a 50 zone', 'patrol'))
check(#W.report(car, 'Left the scene of a crash', 'driver') < 110, 'a report fits on the display')
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('carwords_test failed') end
