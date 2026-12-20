# Game Blueprints that assume one player

Made 2026-12-19 with a scan of the cooked Blueprints (`EdenAlpha1/**`, maps): every function whose bytecode calls
`GetPlayerController(self, 0)`, `GetPlayerCharacter(self, 0)`, `GetPlayerPawn(self, 0)`,
`GetPlayerCameraManager(self, 0)`, `PlayerLibrary.GetEdenCharacter` / `GetPlayerHud*` (player 0 too) or
`GameplayStatics.GetGameMode` (None on a client). 379 functions in 144 Blueprints.

How to read it: player 0 is the local player. Code that runs on each machine for its own screen (HUD, menus,
terminal widgets, weapon sounds and camera shakes of one's own weapon) is right on both sides. What breaks co-op is
code that runs on the host (server) for something the guest does or should feel: there player 0 is always the host.
And any `GetGameMode` on the guest returns None (no game mode on a client).

By area (calls): HUD 356, Player 188, AI 104, expeditions 38, GameInstance 36, terminals 24, weapons 23,
FirstPersonGameMode 22, structure 22, GameState 21, libraries 21, builders 11.

## Already handled by the mod

| Blueprint / function | What the mod does |
|---|---|
| `AlienMainControllerCLASS.FindEnemy` | v85: nearest player (`aliens.lua`) |
| `Eden_PlayerCharacter` death, hit feedback, promotion | v32-v53, v80 (`sync.lua`, `clones.lua`) |
| `PlayerLibrary.GetCurrentGameMode` (clone wait, PDA, map) | v57, v61, v80 |
| `AI_PoiWork_Player` (working at a workstation) | v76 (`wsw|`) |
| `BP_WeaponRackClass` / `ActivateWeaponRack` | v84 (`rack|`, `locker.lua`) |
| `BP_TractorBeamBuilder` | v77 (`tb|`) |
| `BuilderMenuLibrary.DestructModule` | v69 (demolition done by the host) |
| `BP_Harvester` (expedition start uses the host) | v89-v90 travel; one player per world: open, see NOTES |

## v92: one hook for items 1-8 below (`p0.lua`)

A post hook on `GameplayStatics.GetPlayerCharacter` looks at the Blueprint asking (world context) and, on the host
with two players, returns another player: the alien's enemy for humanoid-alien tasks, the holder for weapons, a player
without oxygen for airlocks, else the nearest player (explosions, lichens, eggs, samples, pickups). `GetEdenCharacter`
goes through it too. Crew, bots, robots, Ida and ghosts are left out: they ask ~900 times a second only to turn a
health bar or a head to the local screen. Seen working: egg nests ask and get the nearest player; an alien with the guest
as enemy went into attack mode and killed it. Not seen firing yet: humanoid tasks (no humanoid alien in the test
ship), airlocks, explosions, samples, weapons. Also asking in the ship and not handled: `BP_ShelterJeffreyArea_C`.

## To check, host side (the guest is ignored or the host gets it)

Ranked by how much a co-op game meets it.

1. Rogue humanoid aliens: `BTT_DecideNextAction` (6 calls), `BTT_RogueTrooperDecideNextAction` (3): their
   decisions look at the host only (the v85 FindEnemy fix covers bugs, maybe not troopers).
2. (v98: damage was already right on the host; explosions now shown on the guest) Explosions: `BP_MagmanonGrenadeExplosion`, `BP_MiniRakExplosion` (3 each), `BP_Explosion_CLASS`: damage or
   effects may reach the host only.
3. (v97: oxygen state given to the player in the airlock on both machines; doors and the guest going out not tested) Airlocks: `BP_AirlockCLASS.IsPlayerInNoOxygenArea` / `IsPlayerInOpenSpaceArea`: oxygen and open space checked
   for the host only (a guest in an open airlock may not suffocate or be pulled out).
4. (v95: samples shown on the guest and collected with its collector; credit to the ship not checked) Alien samples and gibs: `BP_SampleCLASS.AddBiomassAndSampleToPlayer`, `TakeAmmunitionForWeapon`: biomass,
   samples and ammo picked up by the guest may go to the host.
5. Weapons run on the host for the guest's shots: `BP_WeaponOutlawShotgun.BurstShot`, `BP_Weapon_MiniFlak.BurstShoot`,
   `BP_WeaponFlamethrower.CheckFlameTorchPath`, `BP_Weapon_BioSucker.CheckIfAlienTargetIsStillInReach`,
   `BP_Weapon_Multikit`, `BP_Weapon_CLASS.HasMaxAmmo`: bursts, flame path or reach measured from the host.
6. Lichens and eggs: `BP_PortareLichen.TeleportPlayerToLichen` (teleports the host), `BP_GustonLichen`,
   `BP_EggNestAlienEgg` (opens when the host is near).
7. Module power: `BP_STRUCTURE_CLASS.PowerOff` / `PowerOn` / `PowerOffHudMsg` / `UpdateModuleDestructions`
   (messages and effects for the host only).
8. Pickups: `BP_DefensesCaseClass`, `BP_SchemePickupCLASS`, `BP_ModuleUpgradeSlot`, `BP_EnergyBarrierClass`,
   `BP_AmmoInteraction.CheckCurrentAmmunition`, `BP_WeaponRackAmmunition`.
9. Crew and bots talking to the player: `CrewMainCharacterCLASS`, `CrewMainController.UpdateIsTalking`,
   `GuardBotCharacter`, `GuardBotController.SetEnemyAttackPoint`, `BP_IdaCallButton`, `Robot_Character_CLASS`.
10. Ship events: `BP_SkyBox.ClusterHazardImpact` / `GenerateClusterThreatRogueCommander`,
    `BP_RelatedShipAssault.StartBoarding`, `BP_PlayerBeaming`, `BP_RelatedCloneChamber.SpawnNewClone` (GetGameMode).
11. Boss and planet: `AlienBossBug` (7 functions), `BossBugController.ForcePlayerAsTarget`, `BP_AirDome`,
    `BP_SiteCLASS` scanning, `BP_PathBlocker`, Genesis battle, `PlantExpeditionGameMode` (waits for the expedition work).

## GetGameMode on the guest (None)

Runs on the guest only if the Blueprint runs there: `AlienCharacterCLASS` (dead, samples), `AlienLibrary` counters,
`CrewAILibrary` process costs/progress, `EnergyLibrary.GetBiomassAmount`, `BP_PlanetResourceCLASS`,
`BP_HealthStationHarvester`, `BP_SecurityGateSml`, `BP_STRUCTURE_CLASS`, `BP_bridgeBuilder`. Values shown on the
guest's screens that come from these read 0 or nothing (as the v70 ship numbers did before `shipstats.lua`).
