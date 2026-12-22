# Roadmap

Follows the Co-op Anything phase map. `[x]` = verified by a test run, see NOTES.md.

## Phase 3: understand
- [x] Identify build, engine (UE 4.23), tooling (UE4SS 3.0.1)
- [x] Listen server via IpNetDriver
- [x] Second instance joins, gets its own possessed character
- [x] Check for OptionalLevelNameOverride in 4.23: not present
- [x] Ship modules on the guest with the host's exact instance names (v66 counter kept in step, v93 exact-name loads with `CreateInstance`, v100 counter lined up with hidden throwaway loads; checked 2026-12-22)
- [x] Log which package names the guest reports and why it is kicked (`debughooks.txt` logs `ServerUpdateLevelVisibility`; cause found in v66 and v100: the server drops a client that shows a level the host does not have)
- [x] Guest sees the ship (levels copied, loading screen and fade removed by the mod)
- [x] Guest movement (character never initialized by the game; the mod initializes it)
- [x] Call the game's own player init on the host for the guest (OnLevelLoadedInitializePlayer / InitializePlayer / InitWeaponsFromSave): decided against (2026-12-22). Its chain runs PromotionNewCaptain, TeleportPlayerToRandomStartPosition, CreatePlayerHud and 2D sounds, all aimed at player 0 = the host. Its useful parts are already done by the mod: equipment (AddEquipmentToInventory), IsPlayerInitialized, the interaction timers (initfix.lua). Planet jump and gravity values are set only outside the ship game mode, and away mode never leaves it. See NOTES
- [x] Guest-to-host action channel (existing string RPC, e.g. ServerChangeName) and host-to-guest (ClientMessage)
- [x] Forward the guest's input actions to the host (InpActEvt_* hooks) and run them on the guest's pawn; handle GetPlayerController(0) assumptions
- [x] Door state sync (v65: guest doors initialised, then the game replicates IsOpening)
- [x] Open passages between modules (v65: connection wall plugs hidden as on the host)
- [x] Ship parts missing on the guest (v74 workstation screens, v75 production state and greenhouse plants)
- [x] Third-person body for remote players (v82: crew body and animation fed by the mod; weapon still at the first-person hand, same body for everyone)
- [x] Crew looks on the guest (v83: body, suit, head, helmet sent by the host, `crw|`)
- [x] Joining player "lost in space" on its own screen (v96: module check started once it stands in the ship)
- [x] Guest start position differs between host and guest: not reproduced in a fresh run (same spot on both sides; the gap came from test teleports)
- [x] Find what the guest's loading screen waits for (`LoadingScreen_Widget_C`), to replace the workaround (v94: it waits for a planet start; hidden with the game's own `DisplayLoadingScreen(false)`)
- [x] Find why the host's screen goes black when the guest joins (HUD FadeOutBorder left opaque)
- [x] Separate save folder for test copies (`Launch_second_window.bat <suffix>`: `Saved_<suffix>`)
- [x] Find out whether the startup crash also happens without UE4SS (2026-12-22: 8 launches without UE4SS and 8 with UE4SS and the mod, no crash; the 15 start-up crashes on record are all from 25-26 Oct with UE4SS 3.0.1, none since the experimental build)

## Phase 4: choose the design
- [ ] Host authority: host runs the whole simulation, guest is a client of UE's own replication
- [x] List which game Blueprints assume a single player (GetPlayerController(0) / GetPlayerCharacter(0)): `docs/SINGLE_PLAYER.md` (2026-12-19, 379 functions, ranked list of what is left)

## Phase 5: build
- [x] Ship layout sync on join (v54) and when modules are built (v66: tested); removal coded, not tested
- [ ] Crew, clones, enemies and infestations (check what the Blueprints already replicate). Done: guest unfrozen after the join and Portare lichens checked (v99), explosions shown on the guest (v98), airlock oxygen state given to the player in the airlock on both machines (v97), alien samples shown on the guest and collected with its right-button collector (v95), crew looks (v83), aliens replicated, aliens target the nearest player (v85), guest shots kill aliens, aliens hurt and kill the guest, alien deaths shown on the guest (v86), infestations (egg nests, lichens, slime) shown on the guest (v87), guest shots destroy a nest and its eggs hatch on both sides, saved nests reach a guest that joins later (v88)
- [ ] Interactions: workstations (v74-v76: screens, state, guest working at one), tractor beam (v77, needs the same galaxy), doors (v65; v111: all 12 doors of the test ship, built modules included, same state on both sides; turbolift and arc doors not in this ship), building UI, galaxy terminal and hyperjump from the guest (v111), orders at the production terminals (clone lab, research, greenhouse: v114; workshop, refinery, security gates: v115). crew jobs shown on the guest and items dumped at its storage and deposit terminals (v116), rescued clone release at the ship assault terminal (v117; v119: checked with a tank spawned by script, no ghost clone on the guest; v120: the tanks' contents copied from the host, checked). v119: deposit and crew-job catch-up checked
- [x] Galaxy on the guest: suns, planets, hazards, merchants, rogues, transmissions, explored field and ship position copied (v78-v79); galaxy map screen works on the guest (v111)
- [ ] Planet expeditions and level travel with two players. v89: the guest follows the host to the planet map (host sends ClientTravel), gets a character, moves, both see each other. v90: way back works (two trips in a row, guest keeps the host's ship). v93: planet ground and sky loaded on the guest under the host's names. v100: real launch from the hangar works both ways with two players (2026-12-20). v101 (2026-12-20): one player on the planet while the other stays aboard, host going down, works both ways (away.lua). v102 (2026-12-20): the guest goes down too (alone or with the host). v103 (2026-12-20): planet filled (resources from the planet's elements, alien waves). v104: harvest by both players into the ship shuttle's cargo. v105 (2026-12-22): sites (scan, scheme pick-up by either player, unlocked on both). v106 (2026-12-22): the shuttle's crew member comes along and harvests; landed shuttle's hatch opened. v107 (2026-12-22): stowaway alien in the cargo, the game's rule. v108 (2026-12-22): harvest line in the collector's log, stowaways checked on a real trip. v109 (2026-12-22): the guest sees the pilot walk animated, drill and beam; loading screen watched while the guest is down. v118 (2026-12-22): pilot stuck in the landed shuttle explained and fixed: the game marks it full when its search finds no rock (pilot.lua puts it back to work). Earlier plan: planned as the planet loaded far away inside the ship map (prototype works, see NOTES) (test used SetupExpedition + StartExpedition)
- [x] Saves: host only; guest progress rules (v110): the ship, crew, research and ammo are the host's save; a guest keeps its clone (name, clone id, sex, tier, ability) and health in the host's `guests_save.txt`, given back at its next join. Not kept: weapons (host's at each join), position. Earlier: Checked (v88): only the host writes a save (on leaving to the main menu, in C++ `UGenesisSaveGame`); the guest's save folder is never written. The game is a roguelike: a host death with no crew left deletes the save
- [x] DLC: same content on both sides? v113 compares them at the join and tells both players when the guest lacks one of the host's (what a missing DLC breaks: not checked, none owned here)

### Player state (in progress)
- [x] Guest weapons, aim and real damage on the host
- [x] Guest sees its own shots and impacts (local PlayerShootsWeapon)
- [x] Guest health bar and hit feedback (shake, red flash)
- [x] Guest death: revive, can move and take damage again
- [x] Keep the guest's hints, death and promotion screens off the host and show them on the guest
- [x] Hold-to-fire for automatic weapons on the guest (v59: real trigger state, host auto-fire loop)
- [x] Guest weapon select keys: both input events fire on each press (equip then holster); send the slot instead (v60)
- [x] Slot-2 weapon visible on the host (fixed by v60, checked by eye)
- [x] Guest focus and Use on screens (v56: the game's interaction timers on the guest's pawn)
- [x] Guest PDA opens with its entry list (v56)
- [x] Guest PDA: all pages and the detail panel (v61: stand-in game mode while the PDA is in hand)
- [x] Lockers for the guest: E opens the locker view (v56)
- [x] Guest leaves the locker by walking away (> 400 units, as in solo; no key needed)
- [x] Locker takes by the guest done again on the host, host stock copied to the guest (v58: turret case, ammo pack)
- [x] Locker weapon pickup by the guest (v84: host's `WeaponRack` list copied to the guest, swap sent as `take|w|`)
- [x] Map (builder) for the guest opens and closes with TAB, run locally (v57)
- [x] Building from the guest's map (v67 host side, v68 guest map: the host checks place, costs and energy). v71: the guest's brush is green or red from the host's check
- [x] Ship numbers on the guest (v70: energy, storage, deposit, biomass, cabins, shield, hyperdrive, element amounts sent by the host; module counts from native GetModuleNum still 0)
- [x] Demolition from the guest's map (v69: guest hover and 2 s hold done by the mod, the host demolishes, pieces removed on the guest with lvl-). Left: hold with the real X key not checked to the end, passages closing again not checked in the ship
- [x] Ship colours identical on both sides (v62, host to guest)
- [x] Painting the whole ship from the guest's PDA (works with v61 + v62: the game runs it on the server)
- [x] "Paint the module" from the guest's PDA (v72: colour swatches and the button, painted by the host)
- [x] Guest PDA hints ("Ranger PDA [T]") no longer on the host's HUD (v64)

### Stability
- [x] No LoopAsync / ExecuteWithDelay (async-thread Lua crashed host and guest); timers on the game thread (v53)
- [x] Few Blueprint script hooks; frequent events polled instead (v48-v52)

### Death rules (owner's choice)
- [x] Original rule for the guest: a death costs a crew member (count goes down, confirmed in game) and the guest comes back as that crew member (v53)
- [x] With two players and no crew left: a player who dies waits; as soon as a crew member is alive again, that player is promoted (v80, tested with a script that empties the crew)
- [x] Game over only when no clone is left for a dead player and the other player is dead too (v80 coded, tested 2026-12-19 with v91: host gets the game's final report, save deleted, guest sees an end-of-game text then goes back to the menu)

## Phase 6: QA
- [ ] Bot-driven tests with two real game clients (coop-anything tools: chaos, flight, bots)

## Phase 7: ship
- [ ] Steam relay (Spacewar) or other NAT-friendly transport. The Epic build has no steam_api64.dll.
- [x] Send the ship layout over the message channel (needed before playing on two PCs)
- [ ] Connection between PCs, owner's choice (2026-12-17): first a free virtual LAN (Radmin VPN) to test on two real PCs; the guest puts the host's virtual IP in host.txt
- [ ] Later: relay through the owner's own dedicated game server (forwards the game's UDP port to the host), so friends install nothing
- [ ] Genesis mission (the game's ending) with two players. Blocked by away.lua: the planet runs in the ship map, so the expedition game mode (boss, eggs, turrets, GenesisInitiatedByPlayer) never runs. Plan: for a Genesis expedition let the game's own trip run (v89/v90 travel.lua: the guest follows by ClientTravel), then relay the guest's Genesis terminal (its game-mode checks fail on a client). Needs a save at a Genesis candidate planet for tests
- [x] Two buttons in the game's main menu: "Host a co-op game" and "Join a co-op game" (owner's request), replacing F9/F8 (v55; the join address still comes from host.txt)
- [x] Save choice when clicking "HÉBERGER (CO-OP)" (owner's request, 2026-12-22): v112 keeps one copy per game, lists them under the button, and a named save from the pause menu ("SAUVEGARDER (CO-OP)")
- [ ] Install as an add-on into the Epic install so DLC still works
