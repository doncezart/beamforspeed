local s = tonumber(os.getenv("SEED")) math.randomseed(s) for _ = 1, 20 do math.random() end
math.randomseed = function() end -- mock_game with chosen dice, see mock_seeds.sh
dofile("dev_tests/mock_game.lua")
