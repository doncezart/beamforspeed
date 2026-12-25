-- "manual" keeps the extension alive across map changes; the game loads it after the mod scripts have run
setExtensionUnloadMode('policecommand_boxTest', 'manual')
setExtensionUnloadMode('beamforspeed_main', 'manual') -- the main game mode; it does nothing until it is started (main menu, or key K)
setExtensionUnloadMode('beamforspeed_career', 'manual') -- its entry in the main menu, and the saves
setExtensionUnloadMode('beamforspeed_loading', 'manual') -- the loading screen of the city
setExtensionUnloadMode('beamforspeed_tuning', 'manual') -- the tuning garage; it does nothing until you drive in
setExtensionUnloadMode('beamforspeed_deck', 'manual') -- the page with your cars, the crew and the rivals; it does nothing until it is opened
