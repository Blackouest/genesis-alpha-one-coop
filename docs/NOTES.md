# Genesis Alpha One — co-op notes

## Phase 0: Triage (2026-10-25)

### Observations (sourced)
- Developer: Radiant Worlds, publisher Team17, released 2019. Steam app 712190.
- Engine: Unreal Engine 4 (Epic developer interview, https://www.unrealengine.com/developer-interviews/how-a-trio-of-developers-elegantly-blended-multiple-genres-to-create-first-person-shooter-ship-builder-genesis-alpha-one).
- Single-player only. Developers said there are no plans for multiplayer/co-op (Steam thread https://steamcommunity.com/app/712190/discussions/0/3809532340214341715; https://playco-opgame.com/genesis-alpha-one/).
- No entry in this repo's DIRECTORY.md, games/, or playbook. No co-op mod found on the web.

### Game identity (observed on owner's install, 2026-10-25)
- Store: Epic Games Store (.egstore manifest; CatalogItemId 983b27f33cff4600990584a9ba37b271, AppName "Puma"). Folder name `Genesis_EGS`.
- Build files dated 2022-07-26. OS: Windows 64-bit.
- `Genesis_EGS/Binaries/Win64/Genesis-Win64-Shipping.exe` 52,022,272 bytes,
  SHA-256 e009335b33199dd5dddc37213823b12180076aa71b9b7e0da5f144af319d953c
- `Genesis.exe` (launcher stub) SHA-256 be78b86cb93bd91e33c16b1c189cfd2ae0851feeb8752652d0c3b87633ec9fa4
- Engine string in exe: `++UE4+Release-4.23-CL-0` -> Unreal Engine 4.23.
- One pak, `Genesis_EGS-WindowsNoEditor.pak` (6.3 GB), pak version 8, encrypted-index flag 0 and zero encryption GUID -> index not encrypted (asset encryption unverified).
- Exe strings: GameNetDriver, PendingNetGame, BeaconNetDriver, DemoNetDriver,
  ReplicatedMovement / OnRep_ReplicatedMovement, /Script/OnlineSubsystemUtils, NoOnlineSubsystem,
  OnlineSubsystemMcp. Engine netcode is compiled in. The class name `IpNetDriver` was not found
  by `strings` (only cvar `net.IpNetDriverUseReceiveThread`) -> whether a listen server starts is
  **unknown**; test at runtime with `open <map>?listen`.
- No steam_api64.dll (Epic build): the Steam Spacewar relay would need the mod to ship its own Steamworks DLL.

### Tools (2026-10-25)
- UE4SS v3.0.1 (latest stable), https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v3.0.1
  - UE4SS_v3.0.1.zip SHA-256 4b47d4bceddd2f561a4e395bfa00924ccfc945af576a2d0c613e6537846c57ec
  - zDEV-UE4SS_v3.0.1.zip SHA-256 af777d2af33fce4d520de35a8665e417376bcc530fec647778012ce6cdf51b2b
  - Zip CRCs OK. NOT yet compared with GitHub's published digests (release page unreachable from this session).
- Dumper-7: source only, no prebuilt release; commit 90d1f390d26e31a1f71d29af56c6bd2f240b7493. Needs MSVC on Windows. UE4SS's own SDK/header dump may be enough for UE 4.23.

### Unknowns
- Whether the shipping build still contains IpNetDriver / listen-server support.
- Whether UE4SS supports this build.
- Claim issue opened by owner: https://github.com/cranebeaker/coop-anything/issues/199 (2026-10-25). No other Genesis issues/PRs found in the repo listing.

### Hypotheses (unverified)
- Path 2 (build from zero). UE4 ships replication in the engine; if the game's
  Blueprints/C++ weren't written for it, player 2 needs a puppet + host-authority sync
  of enemies, ship modules, crew/clones and procedural planets.
- Base tooling: UE4SS (Lua/C++ hooks, console) + Dumper-7 SDK dump, per playbook/engine-families.md.
</content>
</invoke>

## Phase 2: Workspace (2026-10-25)
- Test copy made of the whole install (rsync, size + exe SHA-256 + last-1MiB pak hash match the original). Owner's install untouched.
- UE4SS v3.0.1 (UE4SS_v3.0.1.zip) unzipped into `<test dir>/Genesis_EGS/Binaries/Win64/` (dwmapi.dll proxy).
- UE4SS-settings.ini changes (original kept as .orig): MajorVersion=4, MinorVersion=23, ConsoleEnabled=1, GuiConsoleVisible=1, GraphicsAPI=dx11.
- Added read-only probe mod `Mods/CoopProbe` (F7: log net driver classes, NetDriverDefinitions, world/gamemode/pawn; F9: `open <current map>?listen`).
- Not yet run. Unknown whether the copy launches outside the Epic launcher (exe contains OnlineSubsystemMcp).

## Phase 3: first runtime probe (2026-10-25, owner launched the test copy's Shipping exe directly)
### Observations (UE4SS.log)
- The test copy runs outside the Epic launcher. UE4SS v3.0.1 attaches and finds GUObjectArray etc. with the default config (no game-specific config needed).
- First launch: owner reported a Fatal Error; the log was overwritten by the second launch, so cause **unknown**. Second launch ran fine.
- Classes present: IpNetDriver, IpConnection, NetDriver, DemoNetDriver, OnlineBeaconHost.
- `GameEngine.NetDriverDefinitions`: 1 entry, `GameNetDriver -> OnlineSubsystemSteam.SteamNetDriver` (leftover from the Steam build).
- Start world `/Game/Maps/GameStart_Gb`, GameMode `FirstPersonGameMode_C`, pawn `Eden_PlayerCharacter_C`. World.NetDriver = none (standalone).
- ConsoleEnablerMod: "ConsoleClass, GameViewport, or ViewportConsole is invalid" at start, then registers console keys (F10, ^) once in game.
- Probe v1 F9 failed: `PlayerController:ConsoleCommand` call errors with "UObject instance is nullptr". Fixed in v2 by calling `KismetSystemLibrary.ExecuteConsoleCommand`.
### Hypothesis
- `open ?listen` would fail as-is because SteamNetDriver may be missing from the Epic build; v2 rewrites the definition in memory to IpNetDriver before opening.
- Owner report: DLC content is only available when the game is started through the Epic launcher (entitlement check, likely via OnlineSubsystemMcp / launcher auth args). The test copy started directly has no DLC.
  - Plan: feasibility and sync work without DLC in the test copy; for real play, ship the mod as an add-on (UE4SS dwmapi.dll + UE4SS.dll + Mods/) dropped into the Epic install, so Epic launches it with DLC. Never handle the launcher's auth tokens.
  - Unknown: whether DLC entitlements must match between host and guest.

## Phase 3b: listen server works (2026-10-25)
### Observations (UE4SS.log, probe v2)
- `OnlineSubsystemSteam.SteamNetDriver` and `SteamNetConnection` classes are **missing** in the Epic build, so the stock `GameNetDriver` definition cannot work.
- After rewriting `GameNetDriver` in memory to `/Script/OnlineSubsystemUtils.IpNetDriver` and running
  `open /Game/Maps/LoadGame?listen` through `KismetSystemLibrary.ExecuteConsoleCommand`:
  World.NetDriver = `IpNetDriver /Engine/Transient.IpNetDriver_...`, same GameMode/pawn classes. Windows Firewall prompted (socket opened).
- Owner was in world `/Game/Maps/LoadGame` at the time (not GameStart_Gb). Reopening the map reloads it; whether game progress survives is unknown.
### Next
- Probe v3: F8 joins `host.txt` address (default 127.0.0.1), F7 logs role, client connection count, PlayerControllers and player characters; each instance logs to its own `Mods/CoopProbe/probe_HHMMSS.log`.
- `Lancer_fenetre.bat` in Win64 starts a second windowed instance for a same-PC join test.

## Phase 3c: first same-PC join attempt failed (2026-10-25)
### Observations (per-instance probe logs)
- Two instances of the test copy run at the same time on one PC (second one windowed via Lancer_fenetre.bat).
- **UE4SS key binds fire in every running instance, focused or not.** Each F8/F9 the owner pressed in one window ran in both: the host's `open 127.0.0.1` tore down its own listen server, the client's F9 re-hosted it. So no valid join was attempted; join result **unknown**.
- Host did reach `role: SERVER/listen, client connections: 0` once (10:45:33).
- Main menu world is `/Game/Maps/MainMenu` (MainMenuGameMode_C, MainMenuCharacter_C).
### Fix
- Probe v4: role lock per instance (first F9 -> host, ignores F8; first F8 -> client, ignores F9).
### Lesson for the playbook (UE4SS multi-instance)
- RegisterKeyBind is global across processes on the same desktop; multi-instance tests need a per-instance role (lock, CLI arg or file), not focus.

## Phase 3d: FIRST SUCCESSFUL JOIN (2026-10-25, same PC, 127.0.0.1, probe v4)
### Observations
- Host: `SERVER/listen`, client connections 1, PlayerControllers 2, Eden_PlayerCharacter_C 2. GameMode FirstPersonGameMode_C spawned a second player character for the guest.
- Client: `CLIENT (connected to a server)`, world `/Game/Maps/LoadGame` loaded over the net, sees 2 player characters (replicated), GameMode none (correct for a client), its first PlayerController has Pawn none.
- Owner sees: client window stuck on a loading screen; host screen goes black when the guest joins.
### Hypotheses (unverified)
- Host black screen: single-player Blueprint logic on the new character / PostLogin (GetPlayerController(0), camera fade, view target) acting on the host's own controller.
- Client loading screen: a loading widget waits for game init that only runs on the server or for a possessed pawn.
### Next
- Probe v5 `deep.lua`: F7 dumps every PC (local, pawn, view target, fade), every player character (controller, role, location), streaming levels, widgets in viewport. F6 = stop camera fade + view own pawn on the local controller.

## Phase 3e: startup crash and save-folder finding (2026-10-25)
### Observations
- Intermittent crash at startup (2 of ~8 launches of the test copy), "Unhandled exception", SecondsSinceStart 0, no Lua or key input involved (UE4SS.log ends right after "Event loop start"). Crash reports in `%LOCALAPPDATA%\Genesis_EGS\Saved\Crashes`.
  Stack: ~70 frames of ntdll recursion (+161dd4 / +1623d4) plus frames in Genesis-Win64-Shipping (+1062b02, +10636b8, +10637d7, +13a7eaa, +13ac1f4, +14ac86b, +16079e3, +19e8b91, +1c81846). No UE4SS.dll frames. No PDB, not symbolized.
- Unknown: whether the crash also happens without UE4SS (test: launch with dwmapi.dll renamed).
- **The test copy shares the real game's save and config folder** (`%LOCALAPPDATA%\Genesis_EGS\Saved`): SaveGames/Savegame2.sav and PlayerProfile2.sav were rewritten during tests. Backup of SaveGames + Config taken into `<test dir>/_backup_saves_20261025` (SHA-256 checked). Ground rule 2 needs a per-copy save dir; how to redirect in a UE 4.23 shipping build is unknown.

## Phase 3f: why the guest is stuck (2026-10-25, probe v5 deep dump)
### Observations
- Host: PCs `BP_PlayerController_EdenAlpha_C` x2 (local=true with FirstPersonHUD_C; remote one with its own pawn). Both view their own pawn. Characters role=3 (Authority), remote=2 (AutonomousProxy).
- Client: local PC `BP_PlayerController_EdenAlpha_C` possesses its own `Eden_PlayerCharacter_C` (role=2 AutonomousProxy), HUD FirstPersonHUD_C; host's character visible as SimulatedProxy (role=1); an extra plain `PlayerController` (non-local, no pawn) also exists.
- **Host world has 31 `LevelStreamingDynamic` levels (the ship modules, created at runtime from the save); client has 0.** Runtime-created dynamic level instances are not replicated by UE4.
- Widgets in viewport on both: BlueprintSubtitleWidget_C, PlayerHudWidget_C. No loading-screen UserWidget seen.
- F6 (StopCameraFade + SetViewTarget own pawn) did not clear the host black screen -> not a PlayerCameraManager fade (or not that one). `FadeAmount` read returned an object wrapper, not a number (dump bug).
### Hypotheses
- Guest loading screen waits for the ship levels it never gets.
- Host black screen: unknown, maybe HUD/post-process logic run on the guest's arrival.
### Next (probe v6)
- `levels.lua`: F5 on host writes each streaming level's PackageNameToLoad/WorldAsset + LevelTransform to `Mods/CoopProbe/levels.txt`; F4 on client loads them with `LevelStreamingDynamic::LoadLevelInstance` (same-PC file hand-off, test only).
- deep dump also lists any UserWidget whose class name has load/fade/black/transit/screen, with visibility.

## Phase 3g: ship levels load on the guest, then the guest is kicked (2026-10-25, probe v6)
### Observations
- Host export: 31 dynamic levels, all from `/Game/Maps/Structure/` (GB_Bridge, hm_Divider_Glass*, hm_Corridor_Glass*, su_Greenhouse_medium, hm_Crewq_big, re_storage_sml, Re_TractorBeam, re_refinery_sml...). Instance packages are named `<Short>_LevelInstance_<N>` with N = 32..62 in load order; positions on a 384-unit grid, yaw 0/90/180 only.
- Client: `LoadLevelInstance` returned a valid object for 31/31. Then the guest went back to the main menu; host shows client connections 0, a leftover PC without pawn and a character at 0,0,0.
- Host has a `LoadingScreen_Widget_C` (not in viewport). Client has two `LoadingScreen_Widget_C`, one with visibility 0 (Visible).
### Hypothesis (unverified, matches UE4 source behaviour)
- The client's instances get its own `_LevelInstance_<N>` numbers. When they turn visible the client calls `ServerUpdateLevelVisibility(<client name>)`; the server does not know that package and closes the connection. Module actors are also addressed by those package paths, so the names must match exactly anyway.
### Next (probe v7)
- Export also stores the host's instance short name; import calls `LoadLevelInstance(..., OptionalLevelNameOverride=<host name>)` only if that parameter exists in this build (logs the UFunction's parameters), then lists the client's loaded instance names after 4 s.

## Phase 3h: no level-name override in 4.23 (2026-10-25)
### Observations
- Probe v7 F4 failed before loading anything: `StaticFindObject("/Script/Engine.LevelStreamingDynamic:LoadLevelInstance"):ForEachProperty` -> "UObject instance is nullptr" (UE4SS 3.0.1).
- Exe strings contain `LoadLevelInstance`, `LoadLevelInstanceBySoftObjectPtr`, `_LevelInstance_`, `ServerUpdateLevelVisibility(_Validate)` but **not** `OptionalLevelNameOverride` -> this 4.23 build cannot choose instance names from Blueprint/Lua.
- In the v6 test, host numbers were 32..62 and the client had also loaded its own save before joining, so its numbers may already have matched; client names were never logged. The kick hypothesis is unverified.
### Next (probe v7b)
- Import loads with engine-chosen names and lists the client's instance names every second for 6 s.
- `hooks.lua`: RegisterHook on ServerUpdateLevelVisibility (host sees what the guest reports), ClientWasKicked, ClientReturnToMainMenu(WithTextReason), ClientUpdateLevelStreamingStatus, GameModeBase K2_OnLogout.

## Phase 3i: instance names DO match (2026-10-25 14:02, probe v7b)
### Observations
- Each instance names its first save load `_LevelInstance_1..31`; the host's `?listen` reopen gives `32..62`.
- The guest also loaded its own save first (1..31), so its F4 import produced `_LevelInstance_32..62` in the same order: **identical to the host, all 31** (listed at t+1 s).
- `ServerUpdateLevelVisibility` hook fires on the calling side too (seen in standalone), with the instance package name.
- Up to t+6 s after the import, no visibility RPC from the guest showed up on either side, and no kick/return-to-menu RPC. Connection state after that: pending owner's F7.
### Conclusion so far
- The v6 kick was **not** caused by a name mismatch (or names were already matching then too). Cause still unknown.
- Instance numbering is deterministic per process (a global counter), which a real mod can rely on or line up.

## Phase 3j: guest stays connected with the ship loaded but invisible (2026-10-25 14:05)
### Observations (guest F7 after F4 import)
- Still `CLIENT (connected to a server)`, possesses its pawn, StreamingLevels 31 (names identical to host).
- No `ServerUpdateLevelVisibility` call after the import (its only 31 calls are from its own single-player load before joining) -> the imported levels never became visible.
- `LoadingScreen_Widget_C` x2 on the guest, one with visibility 0 (Visible): this is the endless loading screen.
- Guest's own pawn at 42,-155,319 vs host's view of it at 43,-310,98 (position not converged).
### Next (probe v8)
- F3 (guest): log IsLevelLoaded/IsLevelVisible/ShouldBeLoaded, call SetShouldBeLoaded/SetShouldBeVisible(true) on every level, collapse and remove LoadingScreen_Widget_C.
- Ask owner whether the host's black screen clears when window 1 gets focus back (unfocused render?).

## Phase 3k: ship visible on the guest, both screens black (2026-10-25 14:10, probe v8)
### Observations
- Guest after F4 import: its streaming levels are loaded, visible and ShouldBeLoaded (31/31 visible before F3 forced anything; the v7b "no visibility RPC" was only because the hook does not log it in that case or it came later, unknown).
- F3 collapsed and removed both `LoadingScreen_Widget_C` (visibility 2 and 0). The guest window then shows **black** instead of the loading screen. Host window stays black, focus does not change it.
- Guest still connected, local PC possesses its pawn.
### Derived
- The black on both sides is the same thing and sits under the loading screen. Likely a camera fade, as F6 used `StopCameraFade`, which in UE 4.23 sets FadeAmount to the fade *target* (FadeAlpha.Y), so it cannot clear a fade to black.
### Next (probe v8b)
- F6 now calls `PlayerCameraManager:SetManualCameraFade(0, black, false)` on the local controller of each window.

## Phase 3l: not a camera fade (2026-10-25 14:17, probe v8b)
### Observations
- `SetManualCameraFade(0)` returned ok on the local controller of both windows; both stay black. View targets are the own pawns on both sides.
- Host F7: client connections 1, both characters at stable positions. Guest: connected, 31 visible levels, loading screen removed.
### Hypotheses (open)
- A global MaterialParameterCollection scalar (screen fade / blackout) set by the arriving player's load flow; it would black out every view in the world, host included.
- Pawn camera deactivated, or a post-process volume / camera post-process blackout.
### Next (probe v9)
- F2 render dump: every MaterialParameterCollection with current vs default scalar values (KismetMaterialLibrary.GetScalarParameterValue), pawn CameraComponent active state and post-process weight, camera location, PostProcessVolumes, pawn bHidden, PlayerHudWidget visibility/opacity.

## Phase 3m: full black, no UI at all (2026-10-25 14:35, probe v9)
### Observations
- Owner screenshot: both game windows are completely black, nothing drawn at all.
- F2 render dump (both windows): camera at the own pawn's eye height (host -190,373,178; guest 42,-155,399), pawn not hidden, PlayerHudWidget visibility 4 (SelfHitTestInvisible), opacity 1. No MaterialParameterCollection, pawn CameraComponent or PostProcessVolume was listed (FindAllOf returned none, or the loops failed silently: unknown).
- Exe strings include `SetEnableWorldRendering` / `GetEnableWorldRendering` (UGameplayStatics) and `SetSuppressViewportTransitionMessage`.
### Hypothesis
- The game's load flow calls `UGameplayStatics::SetEnableWorldRendering(false)` while it builds the ship, and the arriving guest re-triggers it on the host (GameMode PostLogin) and on the guest; it never gets re-enabled because the load never "finishes" for two players.
### Next (probe v10)
- F2 also logs GetEnableWorldRendering. F1 calls SetEnableWorldRendering(true) on the local window.
- Hooks: GameplayStatics.SetEnableWorldRendering (who switches it, with what value), GameModeBase.K2_PostLogin.

## Phase 3n: world rendering is on (2026-10-25 14:40, probe v10)
### Observations
- Both windows: `GetEnableWorldRendering = true` while black. F1 `SetEnableWorldRendering(true)` changes nothing. The hook saw no game call to SetEnableWorldRendering (only our own).
- `GameModeBase:K2_PostLogin` hook registered but never fired on the guest's arrival (BlueprintImplementableEvent the game may not implement, or hooks on BP events need another path: unknown).
### Hypothesis
- The frame is rendered but covered: a post-process blendable (helmet/visor, death/clone effect) on the pawn camera or the camera manager, or exposure.
### Next (probe v11)
- F1: `ShowFlag.PostProcessing 0`, `r.DefaultFeature.AutoExposure 0`, `r.TonemapperFilm 0`, list every CameraComponent (owner, active, PostProcessBlendWeight, blendable count) and set their weights to 0.

## Phase 3o: not post-processing either (2026-10-25 14:45, probe v11)
### Observations
- Solo control test (host only, F9 then F1): the image gets brighter, so the F1 console commands do reach the renderer in this build.
- Two-player test: F1 changes nothing on either window; both stay fully black.
- Camera components found: pawn `FirstPersonCamera` (active), `BuilderCharacter_C` camera, `BP_PlayerRemoteCamera_C` (host only), `CameraActor`s (one on host, two on guest), three inactive `CineCameraActor`s, and many terminal/workstation screen cameras (BP_StorageTerminal, BP_GreenhouseTerminal2, BP_HealthStation, BP_GalaxyTerminal, BP_TractorBeamTerminal, BP_RefineryTerminal, StandKeyboardWorkstationPlayer...). None has post-process blendables.
- PlayerCameraManager view target stays the own pawn on both sides (earlier dumps).
### Ruled out
- Camera fade, world rendering switch, post-process overlay, loading screen widget, wrong view target.
### Next (probe v12)
- Log what the game does when the guest arrives: KismetSystemLibrary.ExecuteConsoleCommand, PlayerController.ConsoleCommand, StartCameraFade, ClientSetCameraFade, (Client)SetCinematicMode, SetViewTargetWithBlend, ClientSetViewTarget, SetGamePaused, GameUserSettings.ApplySettings/SetScreenResolution, UserWidget.AddToViewport.

## Phase 3p: probe v12 crashed the game (2026-10-25 14:51)
### Observations
- With v12, the game crashed on reaching the main menu. UE4SS console: "Tried to execute UFunction::FuncPtr hook but there was no function map entry for UFunction: 0000000000000000 None. No original function to execute. Executing ProcessInternal instead.", then Object_ExecuteUbergraph / ProcessInternal.
- Last logged calls before it: AddToViewport StartGame_C (z=1), AddToViewport LoginFailedWidget_C (z=15). The test copy started outside the Epic launcher shows a login-failed widget.
- UE4SS reported "Registered native hook" for the new engine functions (e.g. GameUserSettings.ApplySettings/SetScreenResolution, UserWidget.AddToViewport) and "script hook" for K2_OnLogout.
### Derived (unverified)
- One of the new native hooks patched an exec thunk that MSVC identical-code-folding shares with another UFunction; when that other function ran, UE4SS found no map entry and crashed. Which hook: unknown.
### Lesson for the playbook (UE4SS 3.0.1 on shipping UE4 builds)
- Prefer RegisterBeginPlayPostHook / NotifyOnNewObject / RegisterProcessConsoleExecPreHook and script (BP) hooks over many native RegisterHook calls; add native hooks one at a time.
### Next (probe v13)
- Back to the v10 hook set (ran without crash) plus safe watchers, armed on F9/F8: every actor BeginPlay (class + name), every new UserWidget, every console command.
- v13 first upload had new code appended after `return M` in hooks.lua -> "hooks.lua:23: <eof> expected near 'M'", the whole CoopProbe mod failed to load, so that test logged nothing. Fixed; every script is now syntax-checked with Lua 5.4 (`tools/check_lua.sh`) before it is copied to the game.

## Phase 3q: what the host spawns when the guest arrives (2026-10-25 15:08, probe v13)
### Observations
- Host, at the second the guest joined (15:08:08), only these BeginPlays, no console command, no new widget:
  Genesis_PlayerState_C, CameraActor, PlayerCameraManager, BP_PlayerController_EdenAlpha_C, **BP_PlayerRemoteCamera_C, BP_PlayerInventoryAvatar_C, BuilderCharacter_C**, Eden_PlayerCharacter_C.
- The host's own set (spawned by the `?listen` reopen) has the same helper actors: BP_PlayerRemoteCamera_C, BP_PlayerInventoryAvatar_C, BuilderCharacter_C. So each player gets one of each, but single-player code most likely looks them up as "the" instance.
- Guest side: receives replicated ship modules (`BP_Bld_*`), crew (`CrewCharacterClass_C` with `Crew_HealthStatus_C` widgets), robots (`Rob1_Robot_C`), doors, weapons (pistol, energy barrier, multikit, biosucker, power shotgun, sentry gun), BP_Galaxy_C, Genesis_GameState_C/PlayerState_C, BP_MiniMapPlayer, PlayerSpectator_C. Nothing logged after 15:08:09 on the guest.
- UE object index suffixes count down: newer objects have smaller numbers.
### Hypothesis
- One of the guest's duplicate helpers (most likely BP_PlayerRemoteCamera_C) takes over the host's view or render target.
### Next (probe v14)
- F1 (host only): list the helper actors with owner/instigator/location, then destroy the newest duplicate of BP_PlayerRemoteCamera_C, then BuilderCharacter_C, then BP_PlayerInventoryAvatar_C, then CameraActor, one per press.

## Phase 3r: duplicate helper actors are not the cause (2026-10-25 15:14, probe v14)
### Observations
- Per-player helpers, each with Instigator = its player's Eden_PlayerCharacter_C and no owner: BP_PlayerRemoteCamera_C and BP_PlayerInventoryAvatar_C parked at (0,0,600000), BuilderCharacter_C at (0,0,-199900). Each PlayerCameraManager owns a CameraActor at 0,0,0. Three CineCameraActors (_0, _1, _3) in the map.
- Destroying the guest's BP_PlayerRemoteCamera_C, then its BuilderCharacter_C (host F1 x2+) did not bring the host image back.
### Next (probe v15)
- F1 in both windows: engine screenshots (`shot`, `HighResShot 1`) to tell "the frame is rendered black" from "the frame is fine but not presented".

## Phase 3s: the engine still renders the ship while the window is black (2026-10-25 15:18, probe v15)
### Observations
- F1 in both black windows: `HighResShot 1` wrote one file, `HighresScreenshot00000.png`, 1234x694: a normal, lit view of a ship corridor door with the crosshair. Both windows wrote the same name, so which window it came from is unknown.
- `shot` (the back-buffer screenshot) wrote no `ScreenShot*.png` at all.
### Derived (unverified)
- The scene renders; what fails is presenting the game viewport to the window (viewport draw/present stopped, or something drawn over it at the Slate level, e.g. an engine MoviePlayer loading screen).
- If `shot` also writes nothing in a solo session, its absence means nothing; if it does write in solo, the viewport is not being drawn during the black screen.
### Next (probe v15b)
- F1: host shoots now, client 4 s later (different file numbers). Owner runs a solo control first.

## Phase 3t: the host renders fine behind the black; opening the map brings the image back (2026-10-25 15:22, probe v15b)
### Observations
- Engine screenshots (`HighResShot 1`, scene only, no UMG): host solo 15:22:12 and host while black 15:22:52 show the **same, normal** corridor view (1234x694). Guest 15:22:56 (1280x720): almost empty black world with a single door segment floating (no ship levels were imported in this run).
- `shot` wrote no file even in the solo control -> no information from it in this build.
- Owner: opening the in-game map on the host brought the host image back. Log at that moment: `BuilderModeWidget_C` created, `BP_ShipCamera_C` and `BP_MapSensedAlienRadar_C` spawned (the map is the builder / ship view).
- After the host's `?listen` reopen the game ran `slomo 1` ten times (its own console calls).
- Picture: https://github.com/Blackouest/genesis-alpha-one-coop/blob/main/docs/img/2026-10-25_engine-shots_host-solo_host-black_guest.png
### Derived
- The host's scene is rendered; the black is drawn on top at the UI level (HighResShot excludes UMG). Most likely a full-screen black image inside the HUD widget tree that the guest's arrival turns on (single-player fade logic) and that switching to the builder/map UI turns off.
### Next (probe v16)
- F1: list every visible Image/Border whose widget chain reaches a widget in the viewport, with visibility, render opacity and colour; flag near-black opaque ones. F1 again hides the flagged ones.

## Phase 3u: BLACK SCREEN SOLVED - `FadeOutBorder` in the HUD (2026-10-25 15:30, probe v16)
### Observations
- F1 list on both windows: 128 visible Images/Borders inside viewport widgets. The only full-screen black one is **`Border FadeOutBorder` in `PlayerHudWidget_C`**, visibility 4 (SelfHitTestInvisible), render opacity 1, colour 0,0,0,1. The 17 others are ordinary dark panel backgrounds (PlayerHealthWidget, PlayerCurrentWeapon, AlienMotionTracker, CrewWeaponSelectionItem, TalkScreen, TutorialWarning, ControllerButtonHintWidget, LoadingScreen hint boxes).
- After hiding them (F1 twice): **both windows show the game**. Host: normal first-person view. Guest: world visible behind the "CHARGEMENT" loading screen (LoadingScreen_Widget_C, nested in PlayerHudWidget_C); the **host's weapon is seen moving as the host walks** (live replication works), but no host body (first-person-only mesh).
- LoadingScreen_Widget_C lives inside PlayerHudWidget_C on both machines.
- Picture: https://github.com/Blackouest/genesis-alpha-one-coop/blob/main/docs/img/2026-10-25_both-windows-after-hiding-FadeOutBorder.jpg
### Derived
- The single-player HUD fade (`FadeOutBorder`) is left fully black when the second player arrives, on the host and on the guest. Opening the map/builder UI also clears it (owner's observation).
- Remote players need a third-person body: the player mesh is first-person only.
### Next (probe v17, automatic flow)
- Host: F9 only. Exports the ship levels 6 s later.
- Guest: F8 only. Once connected with a pawn: import ship levels (+4 s), remove the loading screen (+6 s).
- Both: if FadeOutBorder stays fully black for 6 s, hide it. F1 now hides only FadeOutBorder.

## Phase 3v: v17 automatic flow ran, but the fade watch never fired (2026-10-25 15:40)
### Observations
- Host: F9 -> export 31 levels at +6 s. Guest: F8 -> connected with a pawn after 2 s, imported 31/31 levels at +4 s, removed 3 LoadingScreen_Widget copies at +10 s. Both screens stayed black; no "FadeOutBorder hidden" line.
- Owner: opening the map on the host clears the host's black again; nothing clears the guest's.
- Several PlayerHudWidget/LoadingScreen copies exist at once (old ones from earlier map loads).
### Derived
- The watch reset its counter whenever it met a non-black FadeOutBorder copy, so it never reached 3 ticks (bug in v17).
### Next (probe v17b)
- Fade watch counts "any copy black" and hides every black copy after 3 checks; logs copies/black count on change.

## Phase 3w: BOTH WINDOWS RENDER THE SHIP, automatically (2026-10-25 16:00, probe v17b)
### Observations
- Fade watch log: 3 FadeOutBorder copies on each side. Host: none black until the guest joined (16:00:10), then 1 black, hidden at 16:00:14. Guest: 1 black from connection (16:00:11), hidden at 16:00:15. **This confirms FadeOutBorder alone causes the black screen** (only it was hidden).
- Owner screenshot: host first-person view with weapon and HUD hints; guest sees the ship interior (imported modules, lit) with HUD hints. Picture: https://github.com/Blackouest/genesis-alpha-one-coop/blob/main/docs/img/2026-10-25_both-windows-render-ship-v17b.jpg
- Host: everything works. Guest: spawned high up, can only turn the camera; no movement, no weapon selection, no map.
- Earlier dumps already showed the guest pawn at z=319 on the guest vs z=98 on the host.
### Hypothesis
- The single-player load flow disables player input / movement until "loading done", and that event never fires for the guest.
### Next (probe v18)
- F2: dump local PC (move/look input ignored, cursor, interesting bool/number BP vars), pawn (location, velocity, InputEnabled, role, CharacterMovement mode/gravity/speed/active, BP vars), all player characters' locations. F2 again: ResetIgnoreInputFlags, SetIgnoreMove/LookInput(false), pawn EnableInput, SetMovementMode(Walking), SetInputMode_GameOnly.

## Phase 3x: the guest's player character is never initialized (2026-10-25 16:06, probe v18)
### Observations (F2 dump)
| | host's own pawn (server) | guest's own pawn (guest) |
|---|---|---|
| IsPlayerInitialized | true | **false** |
| BlockActionFPSPlayerInput | false | **true** |
| PlayerMovementSpeed | 1400 | **0** |
| CharacterMovement | mode 1 (Walking), active, MaxWalkSpeed 1400 | **mode 3 (Falling), inactive**, MaxWalkSpeed 1200 |
| ReplicatedMovementMode | 1 | 0 |
| location | -189,373,98 | 42,-155,319 (host sees it at 43,-310,98) |
- PlayerController: move/look input not ignored on either side; cursor off.
- Generic fixes (ResetIgnoreInputFlags, SetIgnoreMove/LookInput(false), EnableInput, SetMovementMode(Walking), SetInputMode_GameOnly) all ran, guest still cannot move, switch weapons or open the map.
- Owner: the guest does not see the rest of the ship (only part of it). Which parts are missing: unknown.
### Next (probe v19)
- F2: list init-like functions on Eden_PlayerCharacter_C and BP_PlayerController_EdenAlpha_C; show every player character's init state (host shows its copy of the guest too).
- F2 again: on every uninitialized, non-simulated player character, copy the initialized values (IsPlayerInitialized, BlockActionFPSPlayerInput=false, PlayerMovementSpeed, activate CharacterMovement, MaxWalkSpeed, Walking).

## Phase 3y: GUEST CAN MOVE (2026-10-25 16:17, probe v19)
### Observations
- Host's copy of the guest character (role 3) was also uninitialized: init=false, block=true, speed 0, CharacterMovement inactive. Guest's own pawn (role 2) the same, mode 3. The host's character as seen on the guest (role 1) also shows init=false (simulated proxy, left alone).
- F2 x2 set on both: IsPlayerInitialized=true, BlockActionFPSPlayerInput=false, PlayerMovementSpeed=1400, CharacterMovement active, MaxWalkSpeed 1400, Walking.
- Owner: **the guest now walks** in the ship; **player-to-player collision works**; host sees the guest. A ship door looks closed on the guest but can be walked through (door state not replicated, server-side collision wins).
- Guest still cannot: open the map, take a weapon (the weapon selection HUD appears), use lockers or screens.
- Init-related BP functions found on Eden_PlayerCharacter_C: InitializePlayer, OnLevelLoadedInitializePlayer, SetPlayerInitValues, InitWeaponsFromSave, InitializeFlashlight, InitializePostProcessess, InitializeAlienAbility, SpawnBuilderCharacter, SpawnPlayerRemoteCamera, SpawnPlayerInventoryAvatar, SetLoadedOxygen, SetTutorialAfterLoad, OnLoadingFinishedShowConfirm, PossessFinished, HolsterAndBlockPlayerWeaponSelection, InitializePlayerAfterBuildingMenu, OnGenesisInitiated, TeleportPlayerToRandomStartPosition... BP_PlayerController_EdenAlpha_C: SpawnMapMarker, EnableMouseCursor.
- Picture: https://github.com/Blackouest/genesis-alpha-one-coop/blob/main/docs/img/2026-10-25_guest-moves-v19.jpg
### Derived
- Movement works because UE's CharacterMovement already replicates (client prediction + ServerMove). Everything else the guest does runs the single-player Blueprint locally on the guest, without authority: spawning/equipping weapons, possessing the BuilderCharacter for the map/builder view, using terminals. Those have to run on the host for the guest.
### Plan (next session)
1. Call the game's own init (`OnLevelLoadedInitializePlayer` / `InitializePlayer`, `InitWeaponsFromSave`) on the host for the guest's character instead of copying values.
2. Guest-to-host action channel without new RPCs: an existing reliable server RPC carrying a string (candidate: `PlayerController:ServerChangeName`, hooked on the host), host-to-guest with `ClientMessage`.
3. Forward the guest's input actions (Blueprint `InpActEvt_*` functions, script hooks) to the host and run them there on the guest's pawn; then handle Blueprint code that uses GetPlayerController(0) / GetPlayerCharacter(0) (impersonation window, see the Doors of Trithius write-up).
4. Third-person body for remote players; door state sync; the parts of the ship the guest does not see.

## Phase 4a: guest actions, step 1 (2026-10-25, probe v20)
### Plan
- Guest movement works; every other guest action runs single-player Blueprint on the guest without authority.
- Message channel with existing engine RPCs: guest -> host `PlayerController.ServerChangeName("COOP|...")` hooked on the host; host -> guest `PlayerController.ClientMessage("COOP|...")` hooked on the guest. F6 on the guest sends a ping, the host must answer pong.
- F6 also installs script hooks on every `InpActEvt_*` Blueprint event of Eden_PlayerCharacter_C, BP_PlayerController_EdenAlpha_C and BuilderCharacter_C, so the log shows which input actions the guest's key presses trigger (weapon, map, use).
- Player init is now automatic: host initializes its copy of the guest after the reopen, guest its own pawn after the reveal (`initfix.apply`).

## Phase 4b: channel works; guest actions identified (2026-10-25 16:40, probe v20)
### Observations
- Auto init ran on both sides (host 16:39:39 for its copy of the guest, guest 16:39:50 for its pawn).
- **Channel works both ways:** guest `ServerChangeName("COOP|ping 16:40:10")` reached the host hook from the guest's BP_PlayerController_EdenAlpha_C; host `ClientMessage("COOP|pong 16:40:10")` reached the guest in the same second. No crash from these two native hooks.
- 154 `InpActEvt_*` events hooked (of 486 functions) on Eden_PlayerCharacter_C, BP_PlayerController_EdenAlpha_C, BuilderCharacter_C (`/Game/EdenAlpha1/Blueprints/Player/...`).
- Guest key presses fire locally: `InpActEvt_PC_SelectWeapon_1_..._50/_51` (pressed/released pairs), `PC_SelectWeapon_2_..._48/_49`, `PC_ActivateBuilderMode_..._23` (TAB, map/builder), plus movement events and very frequent `ChangeInputType_90` / `KeyboardAnyKeyConfirm_82`. On the host, TAB also fires `BuilderCharacter_C.InpActEvt_PC_ActivateBuilderMode_18` (the host then possesses its builder); `PC_Fire_25` seen on the host.
### Next (probe v21)
- Guest forwards every own-pawn action event except movement/look/jump/crouch/sprint/input-type noise as `act|<event name>`; host calls that same event on the sender's pawn with an empty FKey. Action hooks now install automatically.

## Phase 4c: forwarding works end to end, actions do nothing yet (2026-10-25 18:28, probe v21)
### Observations
- Every guest action reached the host and ran on the guest's pawn without a Lua error: `PC_SelectWeapon_1/2` (pressed/released), `PC_ActivateBuilderMode_23` (TAB), `PC_HoldUse_12/13`, `PC_Use_19/20`, `PC_Multitool_43`.
- Owner: weapon selection makes the weapon-selection HUD appear **on the host and on the guest**, but no weapon change. Map (TAB), PDA (T), lockers and screens: nothing.
### Derived
- The forwarded Blueprint uses player-0 helpers for UI (host's HUD shows the guest's selection).
- The guest's pawn on the host never got its loadout: our init copied flags only; the game's `InitWeaponsFromSave` never ran for it.
### Next (probe v22)
- F2: per player character, dump weapon/inventory/equipment/builder/tool/slot/item/flashlight/hud/oxygen properties (values, object names, array sizes). F2 again on the host: call `InitWeaponsFromSave` on the guest's character and dump again.

## Phase 4d: the guest has no weapons, and shares the host's HUD (2026-10-25 18:39, probe v22)
### Observations (host side, before and after forwarding the guest's weapon keys)
- Host's own pawn: WeaponSlot1=BP_WeaponPistol_C, WeaponSlot2=BP_WeaponPowerShotgun_C, NoWeapon=BP_NoWeapon_C, Multitool=BP_Weapon_Multikit_C, CurrentWeaponInUse=BP_NoWeapon_C.
- Host's copy of the guest: **WeaponSlot1/2, NoWeapon, Multitool, CurrentWeaponInUse all none**. It has its own BuilderCharacterOwner and PlayerInventoryAvatar.
- **Both pawns point at the same `PlayerHud` (PlayerHudWidget_C_2147482146)**, the host's HUD. On the guest, both pawns also point at the guest's one HUD. So any Blueprint path through `PlayerHud` acts on the local player's HUD.
- Calling `InitWeaponsFromSave` on the guest's pawn on the host did not give it weapons (slots still none); the pcall result printed as a function value, so the call itself may have failed: unknown.
- After the guest's forwarded `PC_SelectWeapon_1/2` and `PC_EquipSentryGun`, the **host's** pawn changed (CurrentWeaponInUse Pistol, IsWeaponEquiped true, CurrentInventorySlot 1, LastSelectedSlot 2) while the guest's stayed empty. Whether the owner also pressed keys in the host window at that time: unknown, but the pattern matches player-0 / shared-HUD routing.
### Derived
- Weapons for the guest must exist on the host: spawn the four weapon actors for the guest (same classes) owned by its pawn, or make the game's init run with the guest as "player 0".
- Forwarded actions need an impersonation window: while the host runs a guest action, player-0 lookups (and the HUD reference) must resolve to the guest.

## Phase 4e: giving the guest its own weapons (2026-10-26, probe v23)
### Plan
- F2 twice on the host now runs `weapons.give`: dump the host's slot weapons with class, attach parent/socket, owner, hidden; call `InitWeaponsFromSave` on the guest pawn with xpcall to get the real error; if slots stay empty, spawn the host's weapon classes for the guest (`BeginDeferredActorSpawnFromClass` + `FinishSpawningActor`, owner/instigator = guest pawn), attach them to the guest's component of the same name and socket, fill WeaponSlot1/2, NoWeapon, Multitool, CurrentWeaponInUse=NoWeapon.
- Set the guest pawn's `PlayerHud` to none on the host so forwarded actions stop driving the host's HUD.
- Test protocol: do not touch the host window while the guest presses keys (to separate guest effects from host input).

## Phase 4f: HUD detached; weapon calls fail (2026-10-26 14:52, probe v23)
### Observations
- Host's weapons: Pistol, PowerShotgun, NoWeapon, Multikit, all attached to the host pawn's `Mesh2P` at socket `HandRight`, no owner; only the current one (NoWeapon) is not hidden.
- Guest pawn on the host: all slots none, PlayerHud = the host's HUD before, set to none by the mod.
- `InitWeaponsFromSave()` and `GameplayStatics.BeginDeferredActorSpawnFromClass(...)` both failed in pcall with an error value that is a Lua function (`function: 00000189BE007250`, same value for all), no text.
- Owner: the guest still has no weapon, **but the host's HUD no longer pops up** when the guest switches weapons (PlayerHud=none on the guest pawn works).
### Next (probe v23b)
- Log the parameter list of InitWeaponsFromSave, BeginDeferredActorSpawnFromClass and FinishSpawningActor; call the error value to get its text; fall back to the CheatManager `summon <class>` and adopt the new actor.
- 2026-10-26 15:03 run: F2 never registered on the host (no dump, no weapons.give), so nothing was tested; the host HUD popped up again because PlayerHud was not cleared in that run (consistent with the previous result).
- Owner: in this game weapons cannot be dropped on the floor; they are stored in and taken from lockers. Possible later route: give the guest weapons through the locker flow.
- v23c: the host's auto flow calls `weapons.give` once a guest pawn exists and is initialized (no key needed).

## Phase 4g: weapon spawn attempts all fail the same odd way (2026-10-26 15:08, probe v23c)
### Observations
- Auto give ran 15:08:03 after auto-init. `InitWeaponsFromSave()` and `GameplayStatics.BeginDeferredActorSpawnFromClass` fail in pcall/xpcall with an error *value that is a Lua function* (same address for every call); calling it errors again with itself; the xpcall message handler output never shows. UE4SS.log has no error text for these calls.
- The `params(...)` diagnostics placed right after produced no log line at all (not even "not found").
- `summon BP_WeaponPistol_C` was executed (the console hook shows it ten times: once per world context/listener) but no new BP_WeaponPistol_C appeared.
- Owner: guest still unarmed; host HUD no longer reacts to guest weapon keys; nothing appears near the host.
### Next (probe v23d)
- Log `debug.getinfo` of the error function, control calls (K2_GetActorLocation, IsLocallyControlled) in the same context, the type of `g.InitWeaponsFromSave`, and a log line on entering `params`.

## Phase 4h: what fails is parameter marshalling (2026-10-26 15:14, probe v23d)
### Observations
- Control calls in the same game-thread context succeed: `K2_GetActorLocation`, `IsLocallyControlled`. `g.InitWeaponsFromSave` resolves (userdata).
- `InitWeaponsFromSave()` and `BeginDeferredActorSpawnFromClass(g, cls, xf, 1, g)` fail with an error value that is a C function (`debug.getinfo`: what=C, src=[C]) -> raised inside UE4SS's C++ call path, not by the game.
- `params()`: ForEachFunction finds both functions (the "not found" line is not printed) but `UFunction:ForEachProperty` errors the same odd way (as in v7), so parameter lists cannot be read with UE4SS 3.0.1 Lua.
- `summon <class>` runs (CheatManager enabled by UE4SS) but spawns nothing: unknown whether the cheat is stubbed in this shipping build.
### Next (probe v23e)
- InitWeaponsFromSave with (), (nil), (false), (nil,nil), (0); BeginDeferredActorSpawnFromClass with the class from StaticFindObject, without owner, with 3 args, with the host PC as world context.

## Phase 4i: all call variants fail on UE4SS 3.0.1; moving to UE4SS experimental (2026-10-26)
### Observations (probe v23e, 15:17)
- `InitWeaponsFromSave` with (), (nil), (false), (nil,nil), (0): all fail with the C-function error value.
- `BeginDeferredActorSpawnFromClass`: class from GetClass or StaticFindObject, with/without owner, 3 args, host PC as world context: all fail the same way. `summon` spawns nothing.
- Calls that work in the same context: K2_GetActorLocation, IsLocallyControlled, SetMovementMode, Activate, LoadLevelInstance (static, on the guest), Blueprint `InpActEvt_*` events.
### Decision
- Try UE4SS experimental: owner downloaded `UE4SS_v3.0.1-1183-gcdbc0b66.zip` from https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/experimental-latest, SHA-256 `e4a47e23e2eeb8379c4fc388d1b1686f01c6c5930d84a2ee4a6a9574b274e681` (zip test OK; not compared with GitHub's digest from this session).
- New layout: `dwmapi.dll` next to the exe, everything else in `<Win64>/ue4ss/` (UE4SS.dll, UE4SS-settings.ini, Mods with mods.txt **and** mods.json). Same settings changes as before (Major 4, Minor 23, consoles on, dx11). Old 3.0.1 files moved to `<Win64>/_ue4ss_3.0.1_backup/`.
- Probe v24: file paths go through `COOP_BASE` (ue4ss/Mods/CoopProbe/ or Mods/CoopProbe/), so the same scripts run on both UE4SS layouts.

## Phase 4j: UE4SS experimental unblocks the calls; GUEST HAS A WEAPON (2026-10-26 15:29, probe v24)
### Observations
- UE4SS `v3.0.1-1183-gcdbc0b66` loads with the same settings; only start-up warnings (ConsoleManagerSingleton found twice, unknown sizes for FStructProperty/FObjectPtrProperty/FEnumProperty, fallbacks to Default__ objects). Connection, rendering, guest movement still work.
- Errors are now readable. `InitWeaponsFromSave` takes one parameter, an array `WeaponSaveData` (its locals: LNextWeapon, Array_Get_Item struct...). `UFunction:ForEachProperty` works now.
- `BeginDeferredActorSpawnFromClass(g, cls, xf, 1, g)` + `FinishSpawningActor` **work**: guest got BP_WeaponPistol_C and BP_WeaponPowerShotgun_C (and the others) attached to its `Mesh2P` at `HandRight`, owner = guest pawn.
- Owner: **the guest holds a weapon, the host sees it move, the guest can fire.** Map, lockers and in-game screens still do nothing for the guest. Host shooting the guest damages the **host**. Guest shooting the host does nothing.
### Derived
- Damage and aim go through player-0 helpers: the forwarded Fire runs on the host with the host's camera as "player 0", and damage on a player character is applied to player 0.
- UE4SS experimental's RegisterHook can override return values (post callback return value), which allows an impersonation window.
### Next (probe v25)
- Host: post-hooks on GameplayStatics GetPlayerController / GetPlayerCharacter / GetPlayerPawn / GetPlayerCameraManager; while the host runs a forwarded guest action they return the guest's PC / pawn / camera manager (index 0 only). The act log shows how many player-0 lookups were redirected. Kill switch: `noimpersonate.txt` in the mod folder.

## Phase 4k: the impersonation window catches nothing (2026-10-26 16:11, probe v25)
### Observations
- The four GameplayStatics post-hooks registered fine, but for every forwarded guest action (Use/HoldUse, Multitool, SelectWeapon, Fire, ActivateBuilderMode) the window redirected **zero** player-0 lookups.
- Owner: guest fire shows no projectile on the guest's screen; on the host a projectile leaves the guest's weapon (only when the host looks at it) in the wrong direction. Lockers, screens, map still dead for the guest. PDA: the guest takes it out but its screen is empty. Guest shooting host: nobody loses health. Host shooting guest: **host** loses health. More crashes than before (three crash dumps today, stacks only show ntdll frames, unattributed).
### Derived
- The input-action events only start things (flags, timers, ticks, montages); the work that uses player 0 runs later, outside a synchronous window. Forwarding raw input to the host does not scale for this game.
- UI (lockers, screens, PDA content, map) is per-machine and must run on the guest; only the world effects must run on the host.
### Change
- Impersonation hooks disabled by default (`noimpersonate.txt`), they did nothing and fire on very hot functions.
### Proposed next step
- Stop guessing from the outside: extract the player Blueprints from the pak (repak, pak v8 unencrypted index) and read their bytecode (kismet-analyzer) to see exactly how Fire, Use, lockers, PDA, damage and builder mode work, then sync each feature deliberately (guest runs UI and local visuals, host runs world effects, messages in between).

## Phase 5a: reading the game's Blueprints (2026-10-26)
### Tools (in tools/, ours, MIT; no game data in the repo)
- `pakread.py`: minimal reader for UE4 pak v8 (this pak: version 8, 25,288 files, unencrypted index, zlib blocks with unnamed compression method). Run on the owner's PC against the test copy; extracts only the requested Blueprints into `<test dir>/_extract` (never published).
- `kismet.py`: reads cooked 4.23 packages (name/import/export maps) and disassembles Kismet bytecode to pseudo-code. The script is located from the end of each function export (BytecodeSize, StorageSize, ..., EX_EndOfScript, then FunctionFlags/EventGraph fields), candidates validated by a clean decode. All 724 extracted Blueprints decode without error (kismet-analyzer needs .NET and repak needs crates.io, both unreachable from this session).
### Findings
- `Eden_PlayerCharacter`: 360 functions, ubergraph of 32,819 bytes on disk. `InitWeaponsFromSave(WeaponSaveData)` just loops and calls **`AddEquipmentToInventory(WeaponID, Slot)`**, which spawns the weapon class from `TerminalLibrary.GetWeaponInfo`, attaches it to `Mesh2P` at the weapon's `PlayerSocket`, hides it, sets **`WeaponOwner = self`**, runs `MultiInitializeWeapon(ID)` and `PlayerHud.UpdateInventoryWeapons()`. Slots: 0 NoWeapon, 1 WeaponSlot1, 2 WeaponSlot2, 3 SentryGun, 4 EnergyBarrier, 5 SampleCollector, 6 MultiTool.
- `BP_Weapon_CLASS.ShootProjectile` aims with `WeaponOwner...GetControlRotation()`. Our v24 weapons had no WeaponOwner, hence projectiles flying the wrong way.
- `UseInteractionObject` does nothing unless `CurrentFocusedPlayerInteraction` (set by `CheckLineOfSightForInteractions`) is valid; then it switches on the interaction type (EPlayerInteractions).
- `PlayerLibrary.GetPlayerHud` returns `GetPlayerCharacter(0).PlayerHud` (or the builder's owner's). Damage events (`ReceivePointDamage` ...) on any player character update `GetPlayerHud(self).UpdatePlayerHealth(Health, HealthMax)`, i.e. the **host's** HUD on the host: the "host loses health" the owner saw is most likely the host HUD showing the guest's health.
- Player-0 lookups per asset: BuilderCharacter 21, FirstPersonGameMode 17, Eden_PlayerCharacter 16, Genesis_GameInstance 10, BP_Weapon_CLASS 6, PlayerHudWidget 5, plus several weapons and terminals.
### Next (probe v26)
- Guest weapons through `AddEquipmentToInventory(hostWeapon.WeaponID, slot)` for every slot the host has (including sentry gun, energy barrier, sample collector, multitool); start with NoWeapon in hand.

## Phase 5b: guest shots aim right (2026-10-26 17:50, probe v26)
### Observations (owner)
- With weapons from `AddEquipmentToInventory`, the guest's shots go in the right direction and hit (impact registered) even when the host is not looking.
- Projectiles and impacts are visible **only on the host**.
- Host shoots guest: the host "takes the damage". Guest shoots host: the host takes damage (expected).
### Derived
- Projectiles/impact FX are spawned by the host for the forwarded Fire and are not replicated. The guest's own pawn has no weapon references locally (slot variables are not replicated), so its local Fire does nothing visible.
- "Host takes the damage" when the host shoots the guest is probably the guest's health shown on the host HUD (GetPlayerHud = player 0); to be checked against real Health values.
### Next (probe v27)
- Host sends `weap|slot:id,...` to the guest after giving weapons; the guest calls `AddEquipmentToInventory` on its own pawn locally, so its local Fire shows its weapon, projectiles and impacts (damage stays authoritative on the host).
- Health of every player character logged on change, both sides.

## v28-v30: guest sees its own shots, health bar
- v28: host sends its PlayerState.Ammunition pool ("ammo|...") and the guest's real health ("hp|h|max") over the ClientMessage channel. Guest health and HUD values now follow the host.
- v29: tracing showed the guest's local Fire input never reaches AttemptToUpdatePrimaryAction, even with ammo and IsWeaponEquiped=true. Calling PlayerShootsWeapon() on the guest's own pawn 150 ms after a press (when the game did not shoot) runs ReduceAmmo -> WeaponShotEffects -> ShootProjectile locally: the guest now sees its projectile and impact. Confirmed in game.
- v30: on a health drop the guest plays the game's hit feedback locally (ClientPlayCameraShake with BP_CameraShake_PlayerHit*, Timeline_HitPostprocess), which otherwise only runs on the host's copy of the pawn.
- Open: hold-to-fire (automatic weapons) only fires once per press on the guest.
- v31: the game's hit feedback works on the guest when driven directly: PlayerCameraManager:PlayCameraShake(BP_CameraShake_PlayerHit*) and PlayerDamagePostProcess (bEnabled, BlendWeight faded by the mod). Confirmed in game.
- v32: guest death. PlayerDies runs on the host copy of the guest pawn, so the death/respawn HUD showed on the host and the game's own revive (health back to 100 after ~2 s) left the guest unable to take damage. The host now keeps the guest pawn off the host HUD, sends "dead|" (guest fades out), and after ~4 s revives the guest next to the host (IsDead/Block cleared, health full, movement on, view target back, death camera removed) and sends "revive|".
- v32 result: guest revives and takes damage again. But the guest pawn's feedback still played on the host (camera shake via GetPlayerController(0), unbound PlayerDamagePostProcess, death fade, promotion screen). Death flow found: PlayerDies -> KillPlayer, PlayerHud.OnPlayerDeath, death camera, StartFadeOut, 2.5 s, PromotionNewCaptain -> FindNewCrewCaptain, RessurectPlayer, crew member promoted then disintegrated (the game's rule: a death costs a crew member). GameOver if none left.
- v33: host hooks ReceiveDamage/ReceivePointDamage/ReceiveRadialDamage/PlayerDies/OnPromotionFinished on the guest pawn and undoes the effects on its own screen (StopAllCameraShakes, post-process off on the guest pawn, StartFadeIn, OnPromotionEnded, view target back).
- v33 result: the low-health hint ("go to the pharmacy") and the promotion panel (name, rank, species) caused by the guest still showed only on the host. v34: host hooks its HUD's ShowTutorialWarning (within 3 s of a guest hit: hidden on the host, sent to the guest as "warn|<id>") and StartShowPromotion (within 20 s of a guest death: PlayerHudWriteCrewStats hidden on the host).
- v34 result: hint now shows on the guest only; host clean. A second guest death did not run the game's death flow: PlayerDies sits behind a DoOnce (Temp_bool_IsClosed_Variable_6) that the game only reopens at the end of its own resurrect path.
- v35 (owner's rule: original death rule): the host waits for the game's promotion (OnPromotionFinished on the guest pawn), then only clears the dead state, reopens the DoOnce and keeps the guest where the game put it (the promoted crew member). Fallback revive next to the host after ~16 s if no promotion happens. Promotion panel forwarded to the guest ("promo|clone|tier|health|alien|name", then "promoend|").
- v35 result: panel shown on the guest but never closed; the guest stayed in place, then the 16 s fallback moved it next to the host. Reason (BP_PromotedCaptain disassembly): the promotion camera's timeline ends with GetPlayerCharacter(0).OnPromotionFinished(false), so the game finishes the promotion on the HOST's pawn, never on the guest's. Second death still skipped the game's flow.
- v36: after a guest PlayerDies, the host polls for BP_PromotedCaptain_C, removes it after 3 s and calls OnPromotionFinished(false) on the guest pawn itself (teleport to the promoted crew member, crew member removed, the game's post-promotion init). Guest closes the panel on "promoend|" (or after 12 s). Logs whether the death DoOnce really reopens.
- v36 result: the guest came back stuck inside a screen (OnPromotionFinished moves it to the crew member's spot, often at a workstation); no promotion screen after the 2nd death; host crashed on the 3rd. Log: the camera poll set its "done" flag inside ExecuteInGameThread, so the LoopAsync never stopped and called OnPromotionFinished ~320 times -> the likely crash. Also the game itself clears IsDead after the promotion, so the mod's revive never ran and the death DoOnce stayed closed.
- v37 (untested): one promotion per death (flag checked inside the game-thread callback), DoOnce reopened when the game revives the guest by itself.
- Next: place the guest on a free spot next to the promoted crew member (not at its workstation); verify 2nd/3rd deaths; with one clone left and two players, wait for a new clone.
- v38 (untested): after the guest's promotion, K2_TeleportTo on its current spot (+30 Z) so the engine's encroachment check moves it out of the workstation.

## 2026-11-08: guest crash on join
- Two guest crashes (UE4SS frames only) about 10 s after joining. Host's level instances were _63.._93 (the host process had built the ship three times); the guest's own counter could not match. On the guest, `levels listed: 0` after import: the instances went into a world the listing did not see, likely the old menu controller's world (FindAllOf still returned it).
- v39: the guest picks the local controller that possesses a pawn; before importing it reads the host's first instance number, probes its own counter with a throwaway instance far below the map, loads and drops extra throwaway instances until the next number equals the host's, then imports and logs host vs guest names. If the guest is already past the host's number it stops the guest flow with a message instead of continuing.
- v39 result: names matched this time (host loaded the save once: _32.._62 on both sides, all 31 listed and visible on the guest), yet the guest still crashed about 1 s after the guest flow finished (after actions.install, before any firediag line). So the level names were not the cause. v39's counter alignment did not log (guest instance names unreadable from LevelStreamingDynamic in 4.23: WorldAsset empty); to revisit.
- v40: guest no longer registers the 7 fire-diagnostic hooks (forced local shot only), plus step traces in the guest flow, to find the crashing step.
- v40 result: no guest crash (the 7 BP hooks on the guest were the likely cause; the forced local shot alone is enough). Three guest deaths in a row: promotion panel on the guest, a crew member replaced, guest placed at the crew member's spot (free-spot teleport fine). On the third death the owner saw the host "take damage" too; host's own Health never changed in the log. Host log also had ~30 "no promotion camera within 20 s" lines: several promotion watches were started for one death.
- v41: one promotion watch per death (no new watch for 15 s after one was handled), camera removed after 1.5 s instead of 3 s, and after the guest's promotion the host clears the guest pawn's HUD link if it points at the host HUD, disables its damage post-process again and repaints the host's own health bar.
- v41 result: HUD text shook on the host (camera shake from the guest's hit, the curved HUD moves with the camera) and the host's health bar dropped on the 2nd and 3rd guest deaths. Cause found in the ubergraph: the guest pawn's damage code calls `GetPlayerHud().UpdatePlayerHealth(Health, HealthMax)`, i.e. the host's HUD.
- v42: host hooks its HUD's UpdatePlayerHealth and puts its own value back when the value is not the host's; after a guest hit, StopAllCameraShakes every 50 ms for 1.5 s.
- v42 result: host health bar fixed (repaint logged). The "text shaking" on the host remained: it is not a camera shake but `GetPlayerHud().FlickerHud()` in the guest pawn's damage code (opens a gate; the HUD's Tick drives the curved HUD material's 'Flicker' parameter for 0.2 s). Guest crashed after its 2nd death: v41's 15 s guard skipped the promotion watch for a death that came 10 s after the previous promotion, so the game finished that promotion on the host's pawn (new BuilderCharacter spawned, guest crashed 7 s later); the 3rd death then never ran the game's flow.
- v43: guard down to 4 s; after a guest hit the host closes its HUD flicker gate and zeroes 'Flicker'; the guest plays FlickerHud on its own HUD.
- v43 result: host crashed at the first hit on the guest, right after the new flicker code (UE4SS-only stack; pcall cannot catch it). Suspect: calling SetScalarParameterValue through `hud.CurvedHudMaterial`. Lesson: don't call methods on Blueprint variables whose type you have not checked.
- v44: only writes `HudDistorionTimer = 1.0` (past the 0.2 s end); the HUD's own Tick finishes the flicker.
- v44 result: no more HUD shaking on the host, but the host crashed at the guest's death, right after the PlayerDies hook returned. v44 forced the flicker timer at every guest event, death included, which sends the HUD's Tick into its "flicker finished" path during the death sequence.
- v45: the flicker timer is pushed only for a hit, and only while the flicker gate is open.
- v45 result: no crash, but the host HUD flickered again (the gate read never returned true from Lua, so the cut never ran).
- v46: hook on the host HUD's FlickerHud; cut the flicker there (timer past its end) unless the host itself just lost health, or the guest is dying.
- v46 result: no flicker on the host, but the host crashed on a hit after the guest's first promotion (UE4SS script-hook dispatch frames, same shape as the guest join crash with the 7 fire hooks). Script hooks on Blueprint functions that the ubergraph calls often look fragile on this build: keep their number low. Also seen: the game runs `slomo 0.15` during a death, which slows the host's world too (later: keep slow motion on the dying player's screen only).
- v47: FlickerHud hook removed; flicker cut from the damage hook as in v44, skipped on the fatal hit and while the guest is dead.
- v47 result: guest crashed at join again, this time in the middle of actions.install (UE4SS log stopped after hook 142 of ~150 InpActEvt_* script hooks on pawn, controller and builder). Together with the earlier crashes this points at the number of Blueprint script hooks.
- v48: input hooks only on the guest, only on its pawn class, and not for movement/look/jump/crouch/sprint (the engine replicates those). The host registers none (forwarded actions are called directly).
- v48 result: no crash on either side (86 input hooks on the guest instead of ~150 on both sides); guest fire and weapon switch still forwarded; no host HUD flicker reported. Deaths 1 and 2 went through the game's promotion; death 3 did not start the game's death at all (IsDead stayed false at -20 health, fallback revive next to the host after ~14 s). Reading `Temp_bool_IsClosed_Variable_6` from Lua returns a TrivialObject, so the DoOnce reset write is not trustworthy.
- v49: if the guest is at 0 health and the game has not set IsDead, the host calls `PlayerDies()` on the guest pawn itself (the function sits after the DoOnce), which runs the game's normal death and promotion.
- v49 result: host crashed at the first hit on the guest (UE4SS script-hook dispatch -> Lua frames, same shape as the v44 crash). v49 did not touch that path, so the crash is intermittent and comes from work done inside hook callbacks (UFunction calls such as UpdatePlayerHealth called from inside its own hook, StopAllCameraShakes, FindAllOf...).
- v50: every host hook callback now only reads its arguments, identifies the guest pawn by full name, and defers the work to the next frame (ExecuteWithDelay + ExecuteInGameThread). Only ReceiveDamage is hooked for hits (ReceivePointDamage/RadialDamage dropped: every hit ran the work twice).
- v50 result: guest crashed right after its flow finished, in the script-hook dispatch of its input hooks (on_action called IsLocallyControlled and sent the RPC from inside the hook).
- v51: guest input hooks only capture the context and do everything on the next frame. The diagnostic hooks (RPC logging, BeginPlay / new widget / console watchers, which ran Lua on every spawn) are off unless debughooks.txt exists in the mod folder.
- v51 result: no join crash; deaths 1-4 all went through the game's promotion (the 3rd started by the mod's PlayerDies call). Host crashed later on a hit, again inside the script-hook dispatch although the callbacks only read their context and deferred the work. The game's `slomo 0.15` during the guest's death also slowed the host.
- v52: the host no longer hooks ReceiveDamage or its HUD's UpdatePlayerHealth. A 20 Hz poll (LoopAsync + ExecuteInGameThread) sees the guest's health drop and then undoes the feedback (shake, flicker, post-process) and repaints the host's health bar. For 15 s after a guest death it keeps the global time dilation at 1. Remaining script hooks on the host are rare events only (PlayerDies, OnPromotionFinished, ShowTutorialWarning, StartShowPromotion).
- v52 result: the host crashed ~5-15 s after the guest joined, before any hit and with no hook firing, soon after the new 50 ms LoopAsync poll started. All recent crashes (host and guest) show the same UE4SS frames: game-thread dispatch -> Lua VM. Best explanation: LoopAsync / ExecuteWithDelay callbacks run on UE4SS's async thread while hooks and ExecuteInGameThread callbacks run on the game thread, in one shared Lua state. More timers (v42 shake loop, v50 deferrals, v52 20 Hz poll) = more crashes.
- v53: every timer now runs on the game thread: `GT_delay` = ExecuteInGameThreadWithDelay, `GT_loop` = LoopInGameThreadWithDelay (both present in this UE4SS build, EngineTick hook found). No LoopAsync or ExecuteWithDelay left in the mod.
- v53 result: no crash on either side through a join and five guest deaths (first clean run of the day). Host: guest hits seen by the poll and undone, world slow motion (0.15) reset to 1 after each guest death, hints moved to the guest, promotions handled (the 5th death started by the mod's PlayerDies). Open: the log shows the same crew member promoted for deaths 1-4 (check in game whether crew members are really consumed).
- Owner confirmed: the crew count goes down by one per guest death. Session end 2026-11-08.

## 2026-12-17: ship layout over the network
- v54: once the guest's pawn is ready, the host sends its exported ship layout as "lvl|i|n|<line>" ClientMessages (one per piece). The guest collects them, waits up to 20 s for the full set, and imports from them; levels.txt is only a fallback on one PC. Lua syntax now checked with tools/check_lua.py (embedded Lua 5.4 via lupa).
- v54 result (run by Claude Code through the desktop, same PC): host sent "levels: sent 31 ship pieces", guest logged "received the host's ship layout (31 pieces)" and "import: using the layout received from the host"; 31/31 levels listed and visible, guest flow done, no crash on either side. Instance names still differ from the host's ("0 with the host's name"), as before.
- Before the run: Savegame2.sav was gone from %LOCALAPPDATA%\Genesis_EGS\Saved\SaveGames (likely a game over at the end of the 2026-11-08 session, after the guest deaths used up the crew). Restored from `_backup_saves_20261025` with the owner's OK. That save has 0 crew and 0 reserve: a guest death may end the game quickly.
- UE4SS key binds reach every game window: pressing F9 with both windows in game made both of them hosts. Order that works: start the host window alone, load the save, F9; then start the second window, load the save, F8 (the host ignores F8).
- Owner checked in game after the v54 run: the guest can walk.

## 2026-12-17: Host / Join buttons in the main menu
- Joining straight from the main menu (F8 without a loaded save) crashed the guest ~60 s after start; its import listed 0 levels (the menu world problem seen in v38). So the buttons keep the proven path: load the save first.
- Menu structure: the main menu is the widget `/Game/EdenAlpha1/Blueprints/HUD/MainMenu/MainMenu.MainMenu_C` (list `ButtonList_Main`, a VerticalBox of 3 Overlays with padding 0,0,0,25; `Btn_Continue`, `TextBlock_Continue`). Traps: an actor in the menu map has the same class short name `MainMenu_C` (FindFirstOf returns it); the menu's widgets are not Blueprint variables; `UserWidget:GetWidgetFromName` is not a UFunction in 4.23. Fix: take the UserWidget of that class that is in the viewport and walk `WidgetTree.RootWidget` with GetChildrenCount/GetChildAt.
- `MainMenuGameMode_C:ContinueGame()` = ResetGameInstance, close the menu video, OpenLevel('LoadGame'): what "Continue the mission" ends with.
- v55: `menu.lua` adds "HÉBERGER (CO-OP)" and "REJOINDRE (CO-OP)" (UMG Button + TextBlock built with StaticConstructObject, style and font copied from Btn_Continue). A click is seen by polling Button:IsPressed every 20 ms (no Lua binding for OnClicked; at 100 ms quick clicks were missed); the role is fixed in that window only, ContinueGame loads the save, and 5 s after the local player is initialized the F9 or F8 handler runs. F8/F9 still work as a fallback.
- v55 result (two windows, driven by Claude Code): host button -> save loaded, listen server, 31 levels exported; join button in the second window -> connected, layout received over the network (31 pieces), guest flow done, no crash. No key pressed.
- Not checked: `tools/check_lua.py` (lupa not installed on this PC); the scripts loaded without a Lua error in UE4SS.log instead.
- Menu entry structure (dump): Overlay (VerticalBoxSlot padding 0,0,0,25) = Image (fill, no texture, DrawAs Image, colour 0.01,0.01,0.01 alpha 0.806, HitTestInvisible: the dark background) + Button (fill) with TextBlock (ButtonSlot padding 4,8,4,8, centred vertically) + Spacer 340x75 (minimum size). The last entry has no bottom padding.
- v55b: our two entries copy that stack from the first entry (brush, colour, style, font, sizes, slot alignments); the gap goes above ours. Same size and background as the game's buttons; host click re-tested: save loaded, listen server, 31 levels exported. Lua syntax checked with tools/check_lua.py (lupa now installed).

## 2026-12-18: lockers, screens, PDA, map for the guest
- Why Use did nothing on the guest: `UseInteractionObject` needs `CurrentFocusedPlayerInteraction`, set by `CheckLineOfSightForInteractions` (a line trace from the pawn's own camera, nothing host-only). The game starts it as a 0.3 s timer in `InitializePlayerAfterPromotion` (with `UpdateCurrentPlayerModule` 0.1 s), which never runs for the guest's own pawn.
- v56: `initfix.lua` starts those two timers on the guest's local pawn (`KismetSystemLibrary:K2_SetTimer`, native timers, no Lua per tick).
- v56 result (two windows, driven by Claude Code): the guest now gets the game's "[E] MAINTENIR" prompt on a screen, and E gives the game's real answer ("BIOMASSE REQUISE POUR FONCTIONNER"). Lockers not found in that room, not tested.
- PDA (T = `PC_Multitool`): `BP_Weapon_Multikit` creates its `MissionPadWidget` on equip for `GetPlayerCharacter(0)`, which is the guest itself on the guest's machine. With v56 the guest's PDA opens and lists its entries, but shows fewer entries than the host's (no alien trust, suit upgrade, ship paint, ship name) and no detail panel (the host shows the captain stats with the character model). The missing parts come from unlocks in `Genesis_PlayerState`: the guest's player state does not carry the host's unlocks.
- Map (TAB = `PC_ActivateBuilderMode`): `ActivateBuildMode` requires `IsPlayerPromoted` (false on the guest) and ends with `GetInstigatorController().Possess(BuilderCharacterOwner)`, which only the server can do. Not working yet.
- Trap: in this UE4SS build `obj:GetFName()` on an empty object property (e.g. the guest's `CurrentWeaponInUse` before it has a weapon, `CurrentPlayerModule`) crashes the game with no Lua error. Always `IsValid()` first. Three guest crashes today came from a debug read without it.
- Trap: the host sends the weapons ("weap|") and the ship layout only at the first join of a session. Restarting only the guest window gives a guest without weapons or PDA: restart both windows for each test.
- Escape on the guest sent `PauseGame` to the host and opened the host's pause menu. v57: `PauseGame`, `Terminal` and `Cheat` input actions stay local (actions.lua SKIP).
- Lockers (left of the room's door, `BP_WeaponRackClass_C`, interaction type 8, needs <= 400 units): with v56 the guest focuses one and E opens the locker view with weapons and ammo. How the guest leaves that view is not found yet (Escape = pause).
- Separate saves: the engine option `-saveddirsuffix=X` makes the game use `%LOCALAPPDATA%\Genesis_EGS\Saved_X` (saves, config, crashes). `mod/Launch_second_window.bat [suffix]` and the kit's `Jouer_coop.bat [suffix]` copy the real saves and config there on first run, then start the game with that option. Tests now use `Lancer_fenetre.bat CoopHost` and `Lancer_fenetre.bat CoopGuest`: the test windows no longer share the real saves.
- Map on the guest, why it failed: `PlayerLibrary.GetCurrentGameMode` tests "GetGameMode is a FirstPersonGameMode"; a client has no game mode, so `ActivateBuildMode` stopped at once. The builder also asks the game mode later (IsLoadingModule, module placement), its exit needs the builder's PlayerState, and the map screen is turned on by the builder's `PossessFinished` (normally after Possess, server only).
- v57 (`map.lua`): TAB on the guest is handled locally (not forwarded). It sets `IsPlayerPromoted`, points the guest world's `AuthorityGameMode` at the FirstPersonGameMode class default object while the map is open, calls `ActivateBuildMode(false, false)`, then `pc:ClientRestart(builder)` (local view and input), copies the controller's PlayerState to the builder, `ReceivePossessed`, `PossessFinished`. When the controller's `IsBuilderModeActive` goes back to false (the game's TAB exit), it clears `AuthorityGameMode` again and calls `ClientRestart(pawn)`. Guard: it only runs in a window started with `-saveddirsuffix`, because the guest's `CanSaveGame()` is true and the map exit may save.
- v57 result (two windows, cold start, driven by Claude Code): TAB on the guest shows the game's map (ship from above, menus, resources, crew), R changes level, TAB closes it, the guest walks again; no crash on either side; no save written in Saved, Saved_CoopHost or Saved_CoopGuest. Building from the guest's map is not tried: any world change must go through the host.
- Dev tool: `hot_host.lua` / `hot_client.lua` dropped in the mod folder runs once in that window (`main.lua`), to try code without restarting both windows.
## 2026-12-18: locker exit and takes
- No exit key exists: `BP_WeaponRackClass` checks each tick that `GetEdenCharacter` (player 0, the guest itself on its machine) is within 400 units and closes (`OnPlayerLeavesWeaponrack`) otherwise. Two windows: the guest opened the locker with E ("[E] PRENDRE LA TOURELLE" shown), walked back with S, the shutter closed.
- Taking from the locker is local only. Weapons in the rack are `BP_Pickup_CLASS` actors spawned in each world; a defense case goes through `TakeDefensesCase`, which lowers the count in the window's own `Genesis_GameInstance` and adds to the pawn's `TurretAmmo`. After E on the turret: guest's own pawn TurretAmmo=1, the host's copy of the guest pawn 0, host's pawn 0. The forwarded Use did nothing on the host (its copy of the guest pawn has no focus). To do: run takes on the host (focus or direct call on the host's copy of the guest pawn) and mirror the result to the guest.
- v58 (`locker.lua`): the guest polls its own stock (`Genesis_GameInstance` TurretCases, BarrierCases, AmmunitionPacks) and weapon slots every 0.5 s; a drop or a new weapon goes to the host as `take|d|type|n`, `take|a|ammoid|n` or `take|w|slot|id`. The host does the same take on its copy of the guest's pawn with the game's own functions (`TakeDefensesCase`, `TakeAmmunitionPack` + `ReduceAmmunitionPack`, `AddEquipmentToInventory` + `ChangeCurrentEquipment`), and sends its stock as `stock|t|b|a1,...` whenever it changes; the guest copies it. UE4SS out parameters: pass a Lua table, it is filled (`out.Success`).
- v58 result (two windows, driven by Claude Code): the guest took a turret case in the locker with E: host log "guest took defense case 1 -> true", host stock 2 -> 1 copied to the guest, the host's copy of the guest pawn has TurretAmmo 1 like the guest. Ammo: the in-game take was not reached (the ammo panel asked for another weapon), so the guest's take was run by script with the game's own calls: host "guest took ammo pack 6 -> ok", stock 8 -> 7 on both. Weapon pickups: none in this save's rack, not tested. Seen in passing: the host's copy of the guest pawn holds NoWeapon while the guest holds weapon 11.
## 2026-12-18: guest auto-fire (v59)
- Cause 1: the two PC_Fire input events (`_24`, `_25`) reach our hooks together on press and again together on release (calling one of them from Lua also fires both hooks). The host ran press+release at once: one shot per press. Same for weapon select: one call of `SelectWeapon_2` ran both events, which equipped then holstered the weapon.
- Cause 2: the game's auto-fire loop (`IsAutoFireing = PrimaryActionIsPressed`, `PlayerShootsWeapon` then `Delay(CurrentWeaponInUse.RateOfFire)`, weapons with `HasAutofire`) never runs on the guest's own pawn (v29), so the guest saw one shot only.
- v59: the guest reads its real left mouse button (`PlayerController:IsInputKeyDown(LeftMouseButton)`), sends `fire|1` on press and `fire|0` on release, and no longer forwards the PC_Fire events. The host calls the game's `AttemptToUpdatePrimaryAction(true/false)` on its copy of the guest pawn (the game's own auto-fire loop runs there). The guest shoots locally once, then again every RateOfFire while the button is down, if the weapon has HasAutofire.
- Ammo is one pool on the host's PlayerState (`sync.lua`): the guest copy's shots lower the host's `PlayerState.Ammunition`, not the guest copy's.
- v59 result (two windows): pistol (11) and weapon 21: one shot per press on both sides. No automatic weapon in the test save, so `HasAutofire` was set on weapon 21 on both sides for the test: 2 s held gave 9 local shots on the guest (200 ms) and 11 on the host (pool 156 -> 145), both stopped on release.
## 2026-12-18: guest weapon select (v60)
- The guest no longer forwards SelectWeapon, Holster, Multitool, EquipSentryGun, EquipEnergyBarrier. It polls its own pawn's `CurrentInventorySlot` (every 100 ms) and sends `slot|n` on change; the host calls `ChangeCurrentEquipment(n, true, false, false)` on its copy of the guest pawn if the slot differs.
- Slots (from `ChangeCurrentEquipment`): 0 none, 1 and 2 weapons, 3 turret, 4 barrier, 5 and 6 tools.
- v60 result (two windows): key 1 -> host copy slot 1 (pistol 11). Slot changed on the guest by script: 2 (weapon 21), 0 (holstered), 1: the host copy followed each time. Firing after the switches still ok. No crash. The AZERTY key 2 could not be sent by the test tool.
- Shortcut: the slot is sent only on change; if the first message is lost before the join, the host copy keeps NoWeapon until the next change.

## 2026-12-18: guest weapon seen from the host (v60)
- Guest placed in the host's view by script, slot 2: the host sees weapon 21 (a rifle) floating where the guest stands. Guest back to slot 1: the host now sees the pistol. "Slot-2 weapon visible on the host" is fixed by the v60 slot sync. The guest has no body yet (first-person mesh only, separate roadmap item).
## 2026-12-18: full PDA for the guest (v61)
- Cause: not the player state unlocks. `MissionPadWidget.InitializeMultitool` adds the Genesis mission, captain stats, ship paint and ship name pages only when `PlayerLibrary.GetCurrentGameMode` says "on the ship" and not boarding. A client has no game mode, same as the map (v57).
- v61: while the guest holds the PDA (inventory slot 6, seen by the v60 slot poll), `map.pda` points the guest world's `AuthorityGameMode` at `Default__FirstPersonGameMode_C`, and puts the empty value back when the slot changes. `map.open` accepts that stand-in if the map is opened with the PDA in hand.
- v61 result (two windows): guest T -> PDA with Mission Genese, captain stats (detail panel with species, health, weapons, character model), alien ability, suit upgrades, transmissions, ship paint, ship name, tutorial. Put away -> "stand-in game mode cleared=true". No crash. Not tried: changing paint or name from the guest's PDA (world changes, would need the host).
## 2026-12-18: ship colours on the guest (v62)
- Cause: the module actors (`ModuleStructure`, native, `bReplicates=false`) exist only on the host (31 there, 0 on the guest). Their `SetColorScheme` gives the meshes of the module's level MaterialInstanceDynamics with a vector parameter `Color`. The guest has the same levels (v54) at the same `LevelTransform` positions but nobody paints them, so its walls kept the default look.
- The same parent material can carry different colours in one module, and some meshes keep their plain material: copying by parent material painted too much (first try). v62 copies slot by slot: the host sends per module `col|x,y,z|r,g,b=actor.comp:slot,...;...` (546 coloured slots in the test save, at most 86 per module) when its `ColorSchema` changes; the guest finds the level by position and the components by actor and component name (identical on both sides), and puts one MID per base material and colour, like the game.
- v62 result (two windows): green walls on the guest as on the host; full material dump of every mesh slot of the 31 levels: identical except 12 slots that are game state (plants, planters, a workstation light). Host repaint by script (`AttemptToColorizeModule`, whole ship, 1,2,3,4): on the guest 3 s later, blue walls, yellow floor, green pipes on both, dump identical again. No crash.
- Not done: painting from the guest's PDA (needs the module actor the guest lacks; would go through the host). Planters and plants are separate game state.
## 2026-12-18: painting from the guest's PDA
- The guest's PDA paint page opens (v61). "Paint the module" is disabled on the guest: `MissionPadWidget` enables it only when `CurrentPlayer.CurrentStructure` (the module actor the player stands in) is valid, and the guest has no module actors (v62 notes).
- "Paint the ship" (`ColorModuleWithPreset(true)` -> pawn `AttemptToColorizeAModule`, called by script on the guest with a new preset): the host repainted the whole ship and v62 brought the colours back to the guest 1 s later, with no mod code for it: the pawn's `AttemptToColorizeAModule` runs on the server. A hook added for it (v63 draft) never fired on the guest and was removed.
- Not checked: the real hold of "Attendre pour peindre le vaisseau" with the mouse (the hold input was not found); the colour swatch click did not seem to select in the test.
- Seen: when the guest takes out its PDA, the host's HUD shows the PDA hints ("Ranger PDA [T]", "Ouvrir la catégorie") too (the guest copy's equipment change talks to player 0's HUD).
## 2026-12-18: guest PDA hints on the host (v64)
- Cause: when the host's copy of the guest took the PDA (slot 6, v60), `BP_Weapon_Multikit` built its `MissionPadWidget` with `InitializeMultitool(GetPlayerCharacter(0))`, i.e. the host, and the widget writes `PlayerHud.UpdateConstantHintButtons` into the host's HUD.
- v64: the host does not mirror slot 6; its copy of the guest holsters (slot 0) instead. The PDA is the guest's own UI, and its world effect (painting) is already a server call of the pawn.
- v64 result (two windows): guest T -> full PDA on the guest; the host's HUD keeps its own hints ("PDA [T]", "Construction de vaisseau [TAB]"). Whole-ship paint from the guest's PDA (script, `ColorModuleWithPreset(true)`) still repaints both sides. No crash.
- Not checked: the PDA's beam-back hold (`OnPlayerStartsBeaming`) from the guest, now that the host's copy holds no PDA.
## 2026-12-18: doors and passages (v65)
- Dump of every level component (visibility, collision, position) on both sides, then diff:
  - 76 components of connection actors (`BP_ConnectionCorridorSmall*`, `BP_ConnectionHubMedium*`, `BP_ConnectionDEFAULT*`, `BP_su_ConCrew*`) are hidden with no collision on the host (passages between joined modules) and shown with collision on the guest. The host-only module actors hide them.
  - Left over: 3 plants (host-only actors) and 3 workstation screens (shown on the host, hidden on the guest); not handled.
- Doors (`BP_DoorSide2Steps_C`, 7 in the start ship) are replicated actors, `IsOpening` replicated with `OnRep_IsOpening`. On the guest `IsInitialized` stayed false: `InitializeDoorway(BelongsToDivider, KeepTransform)` is called by the module actors, so only on the host. The leaves stayed at their open position (-120 instead of -62): the guest saw open doors where the host's were closed. Calling `InitializeDoorway(false, false)` from Lua fails (the first argument is an object).
- v65 (`paint.lua`):
  - host sends `vis|x,y,z|actor.comp,...` per module (hidden components of actors with "Con" in the name), again when the list changes; the guest hides them (`SetHiddenInGame`, no collision) and shows again the ones dropped from the list.
  - guest every 2 s: for each uninitialised door, does what `InitializeDoorway` does (open position = current, leaves moved to closed, shown, `IsInitialized = true`, `OnRep_IsOpening` if already open).
- v65 result (two windows, mod code only): "initialised 5 doors" then 2 more, "hid 72 connection pieces"; the diff shows no connection difference any more. Guest door closed like the host's; the guest walks to it, the host opens it (its copy of the guest is in the doorway) and the guest plays the opening and goes through into the greenhouse. No crash.
- Not checked: a module built during play (new doors and passages), other door classes (`BP_DoorTurbolift`, `BP_DoorArc`).
## 2026-12-18: modules built during play (v66)
- Host-side sync stopped while the host was in map mode: `sync.players()` took "not locally controlled" as the guest, and in map mode the host's pawn has no controller (it possesses BuilderCharacter). Ammo, deaths and the layout send waited until the map closed. Same test in `weapons.lua` and `auto.lua` (weapons given to the guest). v66: the guest is the pawn whose controller is a remote one.
- Building on the host (map, Connexions > Couloir, 1 energy) adds two streaming levels (a corridor and a divider). v66 first try: the guest loaded them and was dropped back to the main menu at once. With `debughooks.txt` the host logged the guest's `ServerUpdateLevelVisibility pkg=hm_Divider_Glass02_LevelInstance_66` while the host has `_63`: the server drops a client that reports an instance it does not have. Two causes: the align probe (`align_counter`) cannot read the number back here and still uses one up, and the host sent the pieces out of order (64 before 63).
- v66 (`levels.lua`): the host checks its streaming levels every 3 s per guest and sends `lvl+|line` (sorted by instance number) for new loaded ones, `lvl-|x,y,z` for removed ones. The guest keeps its own next instance number (highest loaded + 1), uses up numbers with throwaway loads if the host is ahead, refuses (logs) if the guest is past the host, loads, and logs the real name 3 s later.
- v66 result (two windows, host in map mode during the join and the build): "levels: sent 31 ship pieces" with the map open; corridor built -> guest "loading ... as number 63/64", then "loaded on the guest as ..._63 / ..._64", the same names the host reports; the new modules got their colours and passages (v62/v65) 2 s later; guest still in game 30 s later. No crash.
- Not checked: walking into the new corridor on the guest; removing a module (`lvl-`); new doors in a built module (this corridor has none).
- `align_counter` (join) still uses the probe; at join the numbers matched anyway (32..62 on both sides).
## 2026-12-18: building from the guest's map (v67, host side)
- `BuilderCharacter.BuildNewModule` (map click) checks the costs, calls `GameState.RemoveItemsFromStorage`, then `PlaceSelectedBuilderBrush` -> `GameState.SpawnNewBuilderModule(ModuleID, brush transform with Z - 1, PC.CurrentSpaceShipLevel, false, true)`, then `FirstPersonGameMode.ModuleCountToLoad += 1` (`IsLoadingModule` blocks building while it is above 0). `RemoveItemsFromStorage` and `SpawnNewBuilderModule` start with `HasAuthority`: on the guest they do nothing.
- The map's module pieces sit on a small grid at Z = -200000, 1/6 of the ship's scale (corridor piece at -384,-384 = ship level at -2304,-2304). Corridor = module id 0.
- Costs: `BuilderMenuLibrary.ReturnModuleFromID(id, ctx, out)`; UE4SS fills the out table with the struct's fields directly, `MaterialCosts_9_...` is a Lua table of params (`v:get()` -> `ElementID_8_...`, `Amount_6_...`). Corridor `502x1`, others e.g. `3x5 502x5`. 502 is energy (the game's `RemoveItemsFromStorage` skips it). Passing the cost table back to `RemoveItemsFromStorage` from Lua crashed the host (crash report at the same second).
- v67 (`build.lua`): guest hook on `BuildNewModule` reads `CurrentModuleID`, `PC.CurrentBuilderBrush` transform and `PC.CurrentSpaceShipLevel`, sends `build|id|level|t|q|s`, and resets the stand-in game mode's `ModuleCountToLoad`. Host: energy against `GetAvailableEnergy()`, materials with `HasStorageItems` then `RemoveOneItemFromStorage` one by one, then `SpawnNewBuilderModule` and `ModuleCountToLoad + 1`.
- v67 result (two windows, request sent from the guest by script): "module 0 costs 502x1 (energy available 67), paid", "host built module 0 for the guest"; v66 sent the two new levels, the guest loaded them as `_63` / `_64` like the host, colours and passages followed. Module 1 refused: "needs 5 of element 3, not in storage". No crash.
- Not working yet: the guest's map. It opens (v57) but shows 0/0 energy and empty storage, and selecting "Couloir" shows no piece to place. Energy comes from native `GenesisGameState.GetEnergyProduction` / `GetAvailableEnergy`; the guest's game state lists are empty (`AllSpawnedModules` 0 vs 16, `BuildModuleCounts` 0 vs 23, `AllBuildModeDivider` 0 vs 38, crew cabins 0). So the guest hook on `BuildNewModule` is in place but never reached by a real click yet.
- Not checked: paying materials (the host had none); the energy number after building.
## 2026-12-18: the guest's map builds (v68)
- Picking a module: `BuilderModeWidget.SelectModuleFromSelection` needs `EnergyLibrary.CheckResourceCosts`, which compares each cost with `GameState.ReturnStorageItemStatistic` (empty on the guest) and answers "enough" when `GameState.IsRessourceCheatActive` is set. v68 sets that flag on the guest's local game state; the host still checks and pays.
- Placing: the click (`InpActEvt_PC_BuilderPlaceModule`) calls `BuildNewModule` only if `BuilderCharacter.IsBuildingPossible` and no level selection. The player controller's tick sets it from the brush: `CheckIsNotOverlapping` and `HasBuilderBrushConnection` (native `ModuleBuilder`, the parent class of every `BP_Bld_*` actor; lifts use `CheckLiftConnection`).
- On the guest `HasBuilderBrushConnection` is always false: same brush at -384,-384 gives connected=true on the host, false on the guest. The guest has the 16 builder actors (replicated) but none of the 38 `BP_BuildModeDivider_C` actors (native `BuildModeDivider`, no owner, host only), and `GameState.AllBuildModeDivider` is empty there.
- v68: the guest keeps `IsBuildingPossible = true` and the brush green while a brush is out (100 ms loop, `UpdateCurrentBuilderBrushMesh(level, true)`); the host checks the spot before paying: it spawns a brush of the same class (`BuilderMenuLibrary.ReturnBuilderBrushFromType`, `GameplayStatics.BeginDeferredActorSpawnFromClass` / `FinishSpawningActor`, `InitializeBuilderBrush`) at the guest's transform, waits 300 ms, asks `CheckIsNotOverlapping` and `HasBuilderBrushConnection`, destroys it.
- v68 result (two windows, real clicks on the guest's map): "Couloir" selectable, brush shown; a click on a free unconnected spot -> "refused by the host's map check (connected=false, overlapping=false)"; brush moved by script to -384,-384 and clicked -> host "costs 502x1 (energy available 67), paid", "host built module 0 for the guest", guest loaded `_63` / `_64` like the host, colours and passages followed, both windows still up 30 s later, no crash.
- Not done: the guest's map still shows 0 energy and empty storage; every spot is green there and a refused build is only in the log; lifts without plain connection are refused; a mouse-placed valid spot was not found by hand (the valid build used a scripted brush position).
## 2026-12-18: demolition from the guest's map (v69)
- Game path: hover (`BuilderCharacter.CheckIfFocusedBuilderModule`, every frame: line trace under the mouse, keeps a `BP_BUILDER_CLASS_C` only if `StructureActor.ModuleStructure.IsLevelReady()`), hold X (`StartToPressDestructionBtn`: tutorial and last-module checks, sets `ModuleChoosenToDestruct`, `IsDestructingHold`), `UpdateDestruction` counts 2 s, `DestructModule` -> `BuilderMenuLibrary.DestructModule(module, true)`: refund, connections, crew/robots/player moved or killed (`SetCharacterDead`, `LostInSpace`), `K2_DestroyActor`, `RemoveModuleFromAllModules`, energy/storage removal. Host work only.
- On the guest nothing is ever hovered: the `ModuleStructure` actors are host only. v69 picks the module in Lua: mouse ray (`PlayerController.DeprojectMousePositionToWorld`) against each builder actor's `GetActorBounds(true, origin, extent)` (3 arguments in this build), nearest hit, `UpdateModuleIsHovered` for the highlight. The game's per-frame check empties `CurrentHoveredBuilder` again, so a hook on `CheckIfFocusedBuilderModule` writes the pick back. With it the guest's map shows the module panel and "[X] MAINTENIR POUR DETRUIRE".
- UE4SS hooks on these Blueprint functions run after the function (a second callback was never called), and calling a function (`K2_GetActorLocation`) inside the hook returned nothing. So the guest cannot stop `DestructModule` from inside: it takes over the hold instead. After `StartToPressDestructionBtn` it clears `IsDestructingHold` (the game's countdown never runs), counts 2 s itself (`DestructionProgress` set for the UI), stops if `StopToPressDestructionBtn` runs (key released), then sends `del|module id|x,y,z`.
- Host: finds the builder actor with that module id within 2 units, redoes the checks the guest cannot (bridge type 10, powering down, damaged, last module of type 2, engine type 8 while the bridge engine runs), then `BuilderMenuLibrary.DestructModule(builder, true, game state)`.
- v69 result (two windows): corridor built from the guest's map, then `StartToPressDestructionBtn` called by script with the corridor hovered (the quarters hide it from the map camera) -> after 2 s "guest asks the host to demolish module 0 at -384,-384,-200000", host "demolished ... ok", v66 sent `lvl-` for the two pieces, the guest dropped them; both windows up 20 s later, no crash. A real 1 s hold of X on the quarters sent nothing (released early).
- Not checked: a real 2 s hold of X to the end (only the scripted press); the progress bar; the wall plugs coming back on the guest where the corridor was (log shows the host's passage list changed: "hid 4"); the refund on the host.
## 2026-12-18: the ship's numbers on the guest (v70)
- The map's statistics (`BuilderModeWidget.UpdateStatistic`), the cost checks and the PDA read the ship through Blueprint functions: `EnergyLibrary` `ReturnCurrentShipEnergy`, `ReturnTotalAndRemainingShipStorage`, `ReturnTotalAndRemainingShipDeposit`, `GetBiomassAmount`, `ReturnAmountOfCrewCabins`, `ReturnCurrentShieldLevel`, `ReturnCurrentHyperdriveLevel`, `ReturnTotalAmountInStorage(id)`, `ReturnTotalAmountInDeposit(index)`, and `Genesis_GameState.ReturnStorageItemStatistic(id)` (ids up to 500 items via native `GetElementAmount`, 501 biomass, 502 energy). They end in native `GenesisGameState` data or game state values the host's modules fill: 0 on the guest.
- UE4SS hooks on Blueprint functions run after the function, and `param:set(v)` on an out value there changes what the caller gets (test: energy shown 57/99 from 42/99 written in the hook).
- Calling them from Lua on the host: one table per out value, the value comes back under the parameter's name (`lib:ReturnCurrentShipEnergy(gs, a, b)` -> `a.RemainingEnergyAmount`, `b.TotalShipEnergy`); one table for two outs fails ("expected 3 parameters, received 2").
- v70 (`shipstats.lua`): the host reads them every 2 s (element and deposit ids 0..100) and sends `stat|e=67,100;sto=20,20;dep=0,0;bio=0,0;cab=4,5;shi=0;hyp=1;el=...;dpi=...` when it changes; the guest hooks the ten functions and writes the host's numbers into the out values. Once numbers arrived, the guest's `IsRessourceCheatActive` (v68) goes off: costs are checked with the host's real numbers.
- v70 result (two windows): guest map shows "Reserve 0/20", "Energie 33/100", "Cabine d'equipage 4/5" like the host; "Couloir" shows "(67)" and can be placed; resource modules show "(0)" and the refinery gives no piece (no materials), as on the host. No crash.
- Not done: module counts in the statistics (native `GenesisFunctionLibrary.GetModuleNum`, cannot be hooked this way); element amounts only checked at 0 (the host had no materials).
## 2026-12-18: the guest's brush shows the host's answer (v71)
- v68 kept the guest's brush always green. v71: while a brush is out, the guest sends `chk|seq|id|level|t|q|s` when its transform changes (at most every 300 ms, not logged), the host tests the spot and answers `chk|seq|1/0`; the guest sets `IsBuildingPossible` and `UpdateCurrentBuilderBrushMesh(level, ok)` from the answer for its current spot (refused until the answer comes, so a click on a red spot does nothing).
- Host: one hidden test brush per module class is kept (spawned once, `SetActorHiddenInGame(true)`), moved with `K2_SetActorTransform`, checked after 250 ms, then parked at Z -300000 so it never blocks a real module. One test at a time; a waiting placement check is replaced by a newer one, a build check always runs (the build request is still checked on the host).
- v71 result (two windows): brush red on a free unconnected spot; moved by script to -384,-384 -> answer true, `IsBuildingPossible` true; click -> host paid and built, guest loaded `_63`/`_64`; the next brush red again; click on the red spot -> nothing sent. No crash.
- Not checked: a valid spot found with the mouse alone (the map camera hides -384,-384 behind the quarters); several guests.
## 2026-12-18: painting a module from the guest's PDA (v72)
- Three things stopped it on the guest:
  1. Clicks on the PDA screen: in menu mode the game's Fire input presses the pawn's `WidgetInteraction` pointer (`PressPointerKey(LeftMouseButton)`); that input path never runs on the guest, and firediag (v59) turned the click into a shot. v72: firediag presses and releases the pointer itself while `IsMenuModeActive`, and sends no shot. List entries already reacted to hover; buttons and colour swatches now react to clicks too (not every click lands: the PDA moves in the hand).
  2. A colour swatch calls `MissionPadWidget.SetSelectedColor(ColorID, ColorSchemeIndex, ByMouse)` (UE4SS hands them in this order): it paints one part of `CurrentPlayer.CurrentStructure` at once (index 0 guidance, 1 wall, 2 floor) with the pawn's `AttemptToColorizeAModule(module, scheme, false)`. "Paint the module" (`ConfirmButtonPressed` -> `ColorModuleWithPreset(false)`) needs `IsColoringModulePossible`, set in Tick only when `CurrentStructure` is valid. The guest has no module actors, so both did nothing.
  3. On the host, the guest's pawn has no `CurrentStructure` either (set by the module's reverb overlap for player 0 only).
- v72 (`paint.lua`): the guest sets `IsColoringModulePossible` and enables `BTN_PDAColorModule`; hooks on `SetSelectedColor` and `ColorModuleWithPreset(false)` send `paintp|part|colour` and `paintm|w,f,g,h`; the host finds the module whose `ModuleReverbCollision` overlaps the guest's pawn (`IsOverlappingActor`), builds the scheme and calls `AttemptToColorizeAModule` on that pawn; v62 `col|` brings the colours back.
- v72 result (two windows): guest on the bridge, PDA paint page, real click on the red swatch -> `paintp|0|8` -> host painted the bridge, its guidance pipes red on the host and on the guest ("coloured 1 modules"). `paintm` (button, called once by script and once by a real click) -> host "painted ... ok" (same colours, no visible change). No crash.
- Not checked: the wall and floor rows, the button with a new preset, holding "paint the ship" by hand.
## 2026-12-18: door signs on the guest (v73)
- The sign above each door is a `TextRenderComponent` of `BP_DoorSide2Steps` ("DoorwayInfoOutside", ...), "ABCDEFGHIJKL" by default. On the host it gets the room's name (or stays empty) from code that does not run on the guest (not in the door Blueprint; likely the host-only module actors), so the guest showed "ABCDEFGHIJKL" everywhere.
- v73 (`paint.lua`): the host sends `dtx|x,y,z/component|text` per sign (door location + component name) when it changes; the guest writes it with `K2_SetText(FText(text))`.
- v73 result (two windows): host sent 28 signs; guest wrote 28, none left at the default, names as on the host (Reserve, Serre, Pont, Quartiers, Rayon tracteur, Raffinerie; accents kept). No crash.
- Not checked: a door renamed with the PDA during play (the host resends on change), the sign colour.
## 2026-12-18: workstation screens on the guest (v74)
- A targeted dump (static mesh, widget and skeletal mesh components of actors whose class has Work/Screen/Monitor/Terminal/Plant/Station in the name; a dump of every primitive component froze both windows) found two differences left in the start ship: the `WorkstationWidget` of the 3 bridge stands (`AI_PoiWork_Player_Stand*`) shown on the host and hidden on the guest, and 3 `BP_Plant_Fern_03` that exist only on the host.
- `AI_PoiWork_Player.UpdateCurrentProduction` (called from its tick) reads `BuilderModule` (the module's builder actor) and its `WorkstationComponent` (state, current item), sets the interaction text and greyed state, and shows the screen through `WorkstationScreen.UpdateOperatingStatus` when the station is working. `BuilderModule` is set by host-only code; the builders themselves are replicated with their `WorkstationComponent` state (bridge: state 2, category 31 on both sides).
- v74 (`paint.lua`): the host sends `poi|workstation location|builder location` for each `AI_PoiWork_Player`; the guest sets `BuilderModule` to its builder at that location and calls `UpdateCurrentProduction` once (then the game's own tick keeps it up).
- v74 result (two windows): host sent 13, guest linked 13; guest screens shown 3 / hidden 10, as on the host; the bridge's "BOUCLIERS" screen shows on the guest. No crash.
- Not done: the 3 ferns (host-only actors, greenhouse game state). Not checked: the guest working at a station (production started from the guest), the item shown (the guest's replicated item id was 7 where the host's was 5).
## 2026-12-18: workstation state and greenhouse plants (v75)
- Workstations: the guest's replicated `WorkstationComponent` had another current item than the host (bridge item 7 vs 5). v75 adds `state,category,item` to `poi|`; the guest writes them into its builder's `WorkstationComponent` before `UpdateCurrentProduction`, and the host resends when they change.
- Plants: `BP_Plant_*` (parent `BP_GreehousePlant_CLASS`) are spawned by host-only code; their BeginPlay only sets a cull distance. v75: the host sends `plt|x,y,z|class path|pitch,yaw,roll|scale` per plant and `plt-|x,y,z` when one goes; the guest spawns a local copy (`BeginDeferredActorSpawnFromClass` + `FinishSpawningActor`, then `K2_SetActorRotation`) and removes it again.
- v75 result (two windows): bridge state 2 / category 31 / item 5 on both sides; 3 ferns placed on the guest with the host's location, rotation and scale. No crash.
- Not checked: the plants' decaying look (not copied), plants added or removed during play, a production change during play.
## 2026-12-18: guest working at a workstation (v76)
- With v74/v75 the guest gets the game's "[E] MAINTENEZ POUR ACCÉLÉRER LE PROCESSUS" on a working station, and holding E runs `OnWorkstationUsedByPlayer` -> `PlayerWorksOnWorkstation` locally (`OccupyPOI`, `WorkstationComponent.UpdateIsPlayerWorking(true)`), then `PlayerStopsWorking` on release. All of it only on the guest's copy, so the host's production was not sped up.
- v76 (`paint.lua`): the guest hooks `PlayerWorksOnWorkstation` / `PlayerStopsWorking` and sends `wsw|workstation location|1/0`; the host finds its workstation there, sends a crew member away if one occupies it (`ForceCrewToUnoccupyPOI`) and calls the same function.
- v76 result (two windows): the host's bridge `IsPlayerWorking` went true while the guest held E and false on release, twice. No crash.
- Not checked: production actually finishing faster, the host's own controller hint (the host's `PlayerWorksOnWorkstation` calls `ShowControllerButtonHint` on player 0, which only matters with a gamepad), a guest that walks away while holding E.
- Note: when the guest stops working, the game turns its view away from the station; aim again before the next hold.
## 2026-12-18: tractor beam from the guest, guest galaxy (v77)
- The tractor beam terminal (`BP_TractorBeamTerminal`, parent `BP_3ScreenTerminal` < `BP_TerminalCLASS`) and the module related actors (`BP_RelatedActors_CLASS`) have the same host-only `BuilderModule` link as the workstations. v77 sends the link for all three families with `poi|` (29 actors in the start ship).
- Terminal flow: a click on a map cell runs `BP_GalaxySectorMap.SetNewTractorBeamTarget` -> builder `SetTractorBeamTargetPlanet(HoveredPlanetIndex)` -> `CheckIfBeamingIsPossible` (planet of the sun at `GameState.GalaxyShipPosition`, must be debris) -> `ActivateTractorBeam`; the "désactiver" button calls the builder's `DeactivateTractorBeam`.
- v77: the guest hooks those two builder functions (only while its `TractorBeamTerminal` widget is focused, since the builder also calls them itself) and sends `tb|planet|ship x,y|is debris` or `tb|off`; the host calls the same function on its builder. `IsBeamActivated` is not replicated: the host sends `tbs|true/false` and the guest sets it and starts/stops its beam actor.
- Found: the guest's galaxy is its own. `BP_Galaxy` lives in the LoadGame map of each window with `UseRandomSeed`, and `GalaxyShipPosition` is not replicated: in three runs the guest's ship was at 11,19, 3,3 and 19,3 while the host's was at 3,3, and the guest's terminal showed another solar system. So the host refuses a target when the guest's ship position or the debris flag of the pick differ from its own.
- v77 result (two windows): with matching galaxies (one run) a real click on debris made the host beam it (state 2, active). With different galaxies the host refused ("the guest's galaxy differs"). With a matching request sent by script, the guest's terminal switched to "Tractage de débris à bord..." / "DÉSACTIVER LE RAYON"; a real click on that button stopped the host's beam, and the guest's terminal went back. No crash.
- Not done: the galaxy itself (needed for the tractor beam, galaxy map, hyperjumps from the guest's side). Not checked: the beam effect seen from the guest, debris arriving in storage.
## 2026-12-18: the host's galaxy on the guest (v78)
- The galaxy is native (`/Script/Genesis.Galaxy`, held by the game instance). Reflected data: `Galaxy.SunSystems` (array of `SunSystem {PosX, PosY, DangerLevel, SkyboxId, Planets[], GenesisCandidate, HasWormhole}`, `Planet` with element/item/alien arrays), and in the save `GenesisSaveGame.GalaxyData` (`UsedGalaxySeed`, hazards, rogues, merchants, transmissions, explored field). `GalaxyBlueprintFunctionLibrary.GetSun` reads `SunSystems` directly.
- Regenerating the guest's galaxy from the host's seed (`CustomGalaxySettings.RandomSeed` = `UsedGalaxySeed`, then `ResetGalaxy` + `CreateGalaxy`) hung the guest (one core busy, no answer for 40 s). Not used.
- Writing `SunSystems` from Lua works field by field and element by element (`arr[n+1] = {scalars}`, then fill its arrays one element at a time, `arr:Empty()`). Writing a Lua table with nested arrays in one assignment crashed the guest inside UE4SS. An empty FString read back as "0" was our own bug (`gsub` returns two values).
- v78 (`galaxy.lua`): the host serializes each sun to a text line and sends `gxy|i|n|line` (only changed lines, checked every 5 s) and `gxp|x|y` (ship position); once all lines are in, the guest empties its `SunSystems` once and writes the host's suns.
- v78 result (two windows): 106 suns (41 KB) sent and written, 0 errors; same hash on both sides over positions, danger, planet names, debris, seeds (106 suns, 574 planets, 1029 elements, 130 items), ship at 3,3 on both. A tractor beam pick built from the guest's own galaxy (`tb|4|3,3|true`) was accepted by the host and the beam turned on. No crash.
- Not done: hazards, rogues, merchants, transmissions, explored field (galaxy map). Not checked: a real click at the terminal with the copied galaxy (the guest could not be placed at the terminal this run: the host's teleport of the guest did not replicate), hyperjump (ship position update), galaxy map on the guest.

## 2026-12-18: the whole galaxy on the guest (v79)
- `galaxy.lua` now copies any array of the `Galaxy` object by walking the game's own property definitions (`ForEachProperty`, `GetStruct`, `GetInner`): same binary on both sides, so both read the same field order. Message `gxa|field|version|first|total|e1;e2;...`, elements encoded as `{..}` struct, `[..]` array, `"..."` string, numbers, 1/0 bools; `_` for kinds not copied (text, object, class, name, map, set). Chunks of about 1800 bytes. Replaces `gxy|`.
- Copied: SunSystems, Hazards, Merchants, Rogues, Transmissions, SunsystemTransmissions, RegionLevels, IsExploredField, plus the ship position (`gxp|`).
- First run crashed the host inside UE4SS: the encoder read every field, including text/object ones. Skipped kinds are now never read. Second run: nested `ForEach` read `PosX` on a Planet (wrong element type); arrays are now read by index (`arr[i]`, `GetArrayNum`).
- Result (two windows): host sent 106 suns (50 KB), 88 hazards, 9 merchants, 48 rogues (16 KB, sent again when they move), 17 transmissions, 4 sun transmissions, 9 region levels, 18 explored cells; guest wrote all with no error. Per-list hash over the same encoding identical on both sides for all eight lists. No crash.
- Not checked: the galaxy map screen on the guest (the guest could not be moved to the galaxy terminal: a teleport is undone by the server), a hyperjump.

## 2026-12-18: death rule for two players (v80)
- Game path (Eden_PlayerCharacter): PlayerDies -> fade, Delay 2.5 s -> `PromotionNewCaptain(true)`. On the ship it asks `GameState.FindNewCrewCaptain` (from `GameState.CrewAlive`); with nobody left it calls `GameOver(false)`: `IsGameOver`, `SaveMetaGame`, GameOver widget, Delay 5 s, a DoOnce and a Gate, then `GameState.MissionGenesisFailed()` (final report screen, OpenLevel, the save is deleted).
- `PromotionNewCaptain` starts with `PlayerLibrary.GetCurrentGameMode(self, IsOnShip)`; not on the ship and not a planet game state -> it returns and does nothing.
- Tried first: closing the DoOnce/Gate after GameOver. The ubergraph temporaries (`Temp_bool_*`) are not reachable from UE4SS Lua (reads give a TrivialObject, writes do nothing): the game ended anyway (twice, save restored from a backup).
- v80 (`clones.lua`, host): when a player is dead, no crew is alive and the other player lives, the player is put on a wait list; one hook on `PlayerLibrary_C:GetCurrentGameMode` answers `IsOnShip = false` for that pawn only, so its PromotionNewCaptain returns: no game over, no promotion, the player stays dead. When `CrewAlive` is not empty again, the mod calls `PromotionNewCaptain(true)` on that pawn (host first, one player per clone). Both dead with no crew: the game's own PromotionNewCaptain, so its game over. `sync.death_tick` does not revive a waiting guest.
- `tools/kismet.py dism`: prints memory offsets (object refs +4, names +4 bytes), the ones jumps and latent actions use.
- v80 result (two windows, crew emptied by a test script, then put back): guest killed -> waits, no game over after 30 s, host plays on; crew back -> guest promoted by the game (camera, crew 4 -> 3), alive with 100 health, walks. Host killed with no crew -> waits, guest plays on; crew back -> host promoted (crew 3 -> 2). No crash.
- Not checked: both dead with no crew (the real game over, deletes the save), a real clone from the incubator instead of the test script, what the waiting player sees (death view, no message).

## 2026-12-18: message for the player waiting for a clone (v81)
- The HUD's message boxes (log lines, intercom) take ids from the game's tables (`GetLogMessageData`, `StructIntercomMessage`), not free text. v81 writes the text into `PlayerHudWidget.TextBlock_LogMessage1` (SetText + visible), again every 2 s while waiting, and clears it with `UpdateLogMessages`.
- The host shows it itself when it waits, and sends `wait|1` / `wait|0` to a waiting guest.
- v81 result (two windows): guest killed with the crew emptied -> "En attente d'un clone : ..." at the top left of the guest's screen; crew back -> promotion, message gone. Text without accents (accents through FText from Lua not tried).

## 2026-12-18: third-person body for the other player (v82)
- Player pawn meshes: `CharacterMesh0` = `sk_BodyMale` (body only, no head, no anim class, hidden, owner-no-see) and `Mesh2P` (first-person arms, only-owner-see) with the gloves; the other player was only a floating weapon.
- Crew members: one `CharacterMesh0` each (`SK_CyberWarrior_Body` male, `SK_CyberWarrior_Female`, folder `/Game/Characters/AlienHumanoids/CyberWarrior/Meshes/Parts/`), 3 material instances, `HumanoidsAnimBP_C`, same `UE4_Mannequin_Skeleton` as the player's body. The engine function is `SetAnimClass` (no `SetAnimInstanceClass` in 4.23).
- `HumanoidsAnimBP` takes its speed from a crew member: on a player pawn its `Speed`, `Direction`, `IsMoving` stay 0; written from Lua they hold.
- v82 (`body.lua`, both windows): the other player's `CharacterMesh0` gets `SK_CyberWarrior_Body` (loaded by path), a crew member's materials when one wears that body, `HumanoidsAnimBP`, visible; every 100 ms the mod writes Speed (from the position change), Direction, IsMoving, IsOnShip and IsDead.
- v82 result: host sees the guest as a whole crew body (head, suit), standing pose, legs moving when made to walk; on the guest the host's body is dressed and visible, its animation gets speed 200 / moving while the host moves (read in the guest's log; not seen on screen, see below).
- Found: the guest's crew all show the default `sk_BodyMale` (crew looks are not replicated; the guest sees headless crew?). And at its start the guest is at 42,-155,319 on its side but 43,-213,261 on the host, where the host has open bridge space and the guest sees a corridor: the two ship layouts may not match around the bridge. Both to look at.
- Not done: the weapon still floats at the first-person hand; same body for every player (not the captain's clone).

## 2026-12-18: guest start position, crew looks on the guest (v83)
- Guest position gap (42,-155,319 on the guest vs 43,-213,261 on the host in the v82 test): not reproduced in a fresh run. The guest
  starts at 43,-315,98 on both sides; a teleport made on the guest alone is undone by the server at once; a teleport made by the host
  lands at the same spot on both sides. A host teleport onto a spot with no floor sends the guest falling out of the ship
  (Z -90000, both sides agree). The gap was most likely left by test teleports in that session; nothing changed in the mod.
- Crew looks: on the host each crew member has `CharacterMesh0` = `SK_CyberWarrior_Body` or `_Female` with three material
  instances (dynamic, no parameters: their parent is enough), a `Head` (`sm_spaceman_head` or `sm_HumanfemaleHead`) and a `Helmet`
  (empty, or `researchmask` for a researcher). On the guest they keep the class defaults: `sk_BodyMale`, `M_CrewSuitMain`, a
  `mask_simple` helmet. Crew actors are replicated and stand at the same spot on both sides.
- v83 (`body.lua`): the host sends `crw|x|y|CharacterMesh0=mesh:mat,mat;Head=...;Helmet=...` per crew member when the looks change
  (and every 30 s); the guest dresses the crew member nearest that spot (within 300).
- v83 result: four crew members identical on both sides (body, suit materials, head and its materials, research mask). Checked in
  both logs; not seen on the guest's screen (test teleports put the guest's camera in walls).
- Trap: on a `StaticMeshComponent`, reading `SkeletalMesh` gives a non-nil empty object; pick the field by component type.

## 2026-12-18: weapon pickup in the locker for the guest (v84)
- How the locker offers weapons (`BP_WeaponRackClass.ActivateWeaponRack`): it reads player 0's `Genesis_PlayerState.WeaponRack`
  (4 weapon ids, 0 = empty) and spawns one `BP_Pickup_CLASS` (`BP_PickupSrRifle`, ...) per id. Taking one
  (`Eden_PlayerCharacter.CollectPickupItem`) swaps it with the weapon in hand (`AddEquipmentToInventory`, `ChangeCurrentEquipment`)
  and destroys the pickup; the list is not changed. A weapon already held cannot be taken.
- Host's list `11,20,21,0`; the guest's own PlayerState (and the host's copy of it) `0,0,0,0`: the guest's locker showed no weapon.
- v84 (`locker.lua`): the host sends its list as `rack|id,id,id,id` when it changes; the guest keeps it and writes it into its own
  PlayerState every 0.5 s while they differ (the first message can arrive before the guest's pawn exists).
- v84 result (two windows): the guest's locker shows pistol, laser rifle and shotgun; aimed at the rifle, "[E] RAMASSER Fusil laser",
  E: the guest holds weapon 20 in slot 2 (240 ammo), sends `take|w|2|20`, host "guest weapon slot 2 = 20 -> ok", the host's copy of
  the guest holds 11,20 with 20 in hand. In that run the list was written by hand on the guest (the first `rack|` arrived before its
  pawn existed: the retry was added after). Run again with the retry: guest log "weapon rack from host 11,20,21,0 -> 11,20,21,0" at the join, no hand step.
- Not done: both players share one list (the host's); firing the picked weapon from the guest not checked.

## 2026-12-18: aliens with two players (v85)
- Aliens are replicated actors: an alien made on the host appears on the guest at the same spot, with its mesh and animation, and
  its moves follow. Its `Health` is not replicated (host 70, guest 100): cosmetic for now.
- Make aliens the game's way: `AlienLibrary.SpawnAlien(AlienId, Transform, BreedOutReason, IsLoaded, ForceAlienAbility,
  ForceSpawner, WorldContext, out AlienCharacter)` (ids 1..40 seen: 1 Arachnoid02, 10 Cave01, 13 Tyranopode01, 22 EclipseGhost01,
  29-32 Tier1Spore, ...). An actor spawned from its class alone has no stats and stays idle; spawning 39 aliens and destroying them
  with `K2_DestroyActor` was followed by a host crash (ntdll only): use the game's own removal if this is needed again.
- A real alien sabotages first (behavior 6: fuse boxes, doors) and ignores both players standing 200 away; same for host and guest.
- Target choice (`AlienMainControllerCLASS.FindEnemy`): among the perceived enemies it takes the nearest, but keeps player 0
  (`GetPlayerCharacter(0)`, the host on the host) whenever it is perceived within 1800. In a post-hook its `NewEnemy` out value
  reads as an invalid object, but can be set.
- v85 (`aliens.lua`, host): after `FindEnemy`, when the host is perceived within 1800 and a living perceived player is nearer, that
  player becomes `NewEnemy` (`EnemyChanged` true). The host's pawn address is found every 2 s outside the hook.
- v85 result (direct calls of `FindEnemy` with both players perceived): alien 150 from the guest and 526 from the host -> the guest
  (set by the hook); alien 150 from the host and 526 from the guest -> the host (the game's own choice).
- Not checked: the guest's shots hurting an alien (the alien kept running off behind consoles), an alien hitting the guest.

## 2026-12-19: combat with aliens (v86)
- Guest shots hurt aliens: an Arachnoid02 (50 hp) in the corridor took 4 pistol shots from the guest and died on the host
  (`IsDead` true, removed about 40 s later). Its death did not reach the guest: its copy stayed standing with 100 hp.
- Aliens hurt the guest: a Nasty (`SpawnAlien(19, ...)`) next to the guest took it from 100 to 0, the guest went through
  its fade, promotion panel and new crew member; the alien then went for a crew member, then the host.
- v86 (`aliens.lua`): the host sends `adie|x|y|z` when an alien dies; the guest sets its nearest copy dead and calls the
  game's `AttemptToLetCharacterDieVisuals`: its copy dropped into the death pose. Seen in one run.
- In an earlier run a dead alien's copy stayed on the guest at 0,0,0 after the host removed it; in the v86 run it was
  removed. v86 hides a dying copy found at the origin (fallback, not seen working).
- Alien `Health` is not replicated (only the death matters on screen; no alien health bar seen).
- Test trap: teleporting the guest from the host (`K2_TeleportTo` on the server's copy) left it stuck: the server kept it
  in Falling mode, the client at another spot, neither moved again (ignore-input flags reset did not help). Restart
  instead of teleporting the guest; teleporting the host and the aliens is fine.
- `GameplayStatics.ApplyDamage`, `AttemptToSetCharacterDead` and `FellOutOfShipBP` from Lua did not kill an alien.

## 2026-12-19: infestations (v87)
- How the game does it: each module holds "shelters" (`BP_Shelter_CLASS`: `BP_ShelterMainArea*`, `BP_ShelterJeffreyArea*`,
  93 in the test ship, level actors on both sides). `Shelter.InitializeEggNest(AlienID)` spawns the egg nest
  (`BP_EggNestAlienEgg`) or a lichen, sets up the shelter's slime actors (`BP_AlienSlime_CLASS`, 147 in the ship) and turns on
  the tick that grows them. `GameInstance.SpawnEggNest(shelter, id)` only calls it; an alien's `LayEgg` reaches it on the
  host only (`HasAuthority`). Destroying the nest runs the shelter's `OnEggNestDestroyed`: rot the slime, hide the
  dripping, `IsOccupied` false.
- Before v87: shelters and slime identical on both sides at the start (no infestation in the test save); an infestation
  made on the host would stay host-only (shelters are not replicated).
- v87 (`infest.lua`): the host sends `shl|x|y|id` when a shelter's infestation changes (0 = cleared); the guest calls
  `InitializeEggNest(id)` on the shelter at that spot and keeps the nest for display only (tick and collision off: eggs
  hatch on the host); on 0 it rots the slime, hides the dripping and the nest.
- Test (two shelters infested from the host with alien 1): both sides 2 occupied, 2 nests, 3 slime actors grown, the same
  nest and slime on both screens. `DestroyEggNest` on the host: the guest's nest and slime went away too.
- Not seen: an egg hatching (no alien appeared during the test), the guest shooting a nest, infestations saved and loaded.
- Test trap: `GetFunctionByName` + `ForEachProperty` on a UFunction from Lua crashed the host (Fatal error).

## 2026-12-19: nests shot by the guest, saved infestations, saves (v88)

- Guest shooting a nest (pistol, 9 shots at `BP_ShelterMainArea10`): the host's nest was destroyed, the host sent
  `shl|-83|-692|0`, the guest's nest and slime went away, and 3 aliens hatched on the host, seen as 3 aliens on the guest.
- Saves: only the host writes one (C++ `UGenesisSaveGame`, filled by `Genesis_GameInstance.GetSaveGameData`), here when
  it went back to the main menu. The guest's save folder was not written in any session. Nothing to do for now: the
  guest's progress is the host's ship.
- Reload with infestations: the host sent the 12 saved nests once, at the join, before the guest's shelters existed,
  so the guest got none. v88: the host remembers what it told each guest controller, and the guest keeps the
  messages it cannot place yet and retries every 2 s.
- The first retry crashed the guest (Unhandled exception) right after it started the nests: its own modules (from its
  save) are swapped for the host's at the join. v88 waits until the import is 15 s old (`levels.imported_at`).
- Test (backup save, 3 shelters infested on the host before the join): guest 3 occupied, 3 nests, 4 slime grown, same
  as the host, no crash.
- Trap: the game is a roguelike. While the guest was crashed, aliens killed the host, and with no crew left the game
  deleted `Savegame2.sav` (restored from `_backup_saves_v80_coophost`).

## 2026-12-19: planet expeditions with two players (v89)

- How the game does it: `GenesisPlayerCharacter.StartExpedition()` (C++, called by `BP_Harvester` once the shuttle
  leaves) makes a seamless travel from the ship (`/Game/Maps/LoadGame`) to `/Game/Maps/Expeditions/ExpeditionMain`
  (game mode `PlantExpeditionGameMode_C`), which streams a `PLANET_*` level and a `Suns/SKYBOX_*` level
  (`_LevelInstance_1`, `_2`). `StopExpedition()` travels back to `LoadGame` and the ship is rebuilt (new instances 63..93).
- Clients are never told: the guest's controller follows on the server, but the guest stays on the old map, and the
  server ignores its `ServerNotifyLoadedWorld` (the engine only accepts it after the server called `ClientTravel` on
  that controller, which counts the travel).
- v89 (`travel.lua`): when its map changes, the host calls `ClientTravel(map, relative, seamless)` on each guest's
  controller. The guest travels (through `TransitionMap`), the game gives it a character, and the guest re-runs the
  character init (`initfix`) for 40 s. A guest still without a character after 20 s on an expedition map gets
  `RestartPlayer` (not needed in the last runs).
- Test (forced expedition from hot code: `SetupExpedition(ship position, 0, {})` + `StartExpedition()`; the host starts
  at 0 health with no crew, so the test kept both players at 100): the guest arrived 1 s after the host, had its
  character, moved (89,-90 -> 89,-217, same on both sides) and saw the host's body.
- Guest crashes found and fixed:
  - Loading the expedition sky level with our level code crashed the guest (twice): expedition levels are not loaded
    on the guest for now, so it sees the shuttle but not the planet ground or sky.
  - On the way back, the removal orders the host sent on the way out (the whole ship) were still queued and were
    applied right after the ship's reload: loading and dropping the same level crashed the guest. A newer order for
    the same spot now replaces an older one, and no level is loaded while the guest's map changes (`busy_until`).
- Still broken: back on the ship, the guest reloads the 31 modules with the host's numbers and is disconnected 3 s later
  (back to the main menu, no crash). Blocking that loading kept it connected but on a black screen. No engine log in
  the shipping build to see why; next: load the pieces one by one, or check what the client sends after a travel.
- Trap: `StartExpedition` with an empty crew gives the host 0 health; with no crew left the clone rule then ends the game.

## 2026-12-19: way back from an expedition (v90)

- Cause of the v89 disconnect: back on the ship the host rebuilt its modules as `_LevelInstance_63..93`, but the guest's
  real instance counter was elsewhere (125 once): the mod guessed it from the highest loaded instance. The guest then
  reported `Gb_Bridge_LevelInstance_125`, a package the server does not have, and the server closed the connection
  (seen with a hook on `ServerUpdateLevelVisibility` on the host).
- A streaming level's instance name is readable at once with `GetWorldAssetPackageFName()` (no need to wait for the
  load): the guest now reads its real counter from a throwaway instance.
- The counter can only go up, so the host keeps ahead: on arriving on an expedition map it uses up 300 numbers (small
  module loaded far away and dropped). Back on the ship the guest skips up to the host's numbers, 50 per 2 s:
  skipping ~240 in one go (with the bridge level) crashed the guest (stack overflow).
- No level loading in the 2 s tick where the guest's world changed (a skip had started during the map change).
- Test: two round trips in a row, 31 modules with the host's names each time, guest connected, positions equal.
- After an expedition the characters can be sick (game message "crew member sick", blurred view): game rule.
- `AddMovementInput` from Lua moves a character only ~10 units in 2 s, host and guest alike, before and after an
  expedition: not a movement test. Keys sent to the windows did not move either character this time: walking after
  the way back is still to be checked by hand.
- One world per server: when the host leaves for the planet the ship map is unloaded for everyone, so a player cannot
  stay aboard. The shuttle compares the boarded player with player 0 (the host): a guest boarding alone does not
  start the travel (not tried in game: the test save has no hangar).

## 2026-12-19: one player on the planet, the other aboard (prototype)

- Owner's choice: one player can go to the planet while the other stays on the ship. A server has one world, so the
  game's own travel (whole server to `ExpeditionMain`) cannot do it.
- Prototype (host alone, hot code): in the ship map, `LoadLevelInstance` of `/Game/Maps/Expeditions/ExpeditionMain`,
  `PLANET_Hunanshang_Desert` and `Suns/SKYBOX_Huanshang_Sunset2Red`, all at X = 600000. No crash; loaded in ~20 s.
  The host teleported there stood in the landed shuttle (`BP_Harvester`, its own `NetworkPlayerStart` at
  600021,-90,245), then outside on the desert ground with the planet sky and the shuttle above. Back on the ship the
  lighting was unchanged. The shuttle's shield worked on its own ("you are leaving the harvester's shield").
- `ExpeditionMain` holds the landed shuttle (terminal, screens, health station, weapon rack, storage), deposits,
  guards, alien spawners and an air dome. What is missing in the ship map is `PlantExpeditionGameMode` (crew spawn,
  resources into the shuttle, alien eggs and ships, Genesis battle, pause) and the C++ expedition start/stop.
- Plan: catch the game's expedition start (`StartExpedition`) and, instead of the travel, load those three levels
  far away (host, then the guest through levels.lua), teleport the player who boarded the shuttle to its start,
  bring them back to the hangar on `StopExpedition`, and redo the game mode's parts one by one (crew, resources,
  aliens). The other player keeps playing aboard.

## 2026-12-19: how the shuttle starts a trip, and a hangar for tests

- The trip starts in `BP_Harvester`'s event graph: `GetEdenCharacter` (player 0, the host) then
  `GenesisPlayerCharacter.StartExpedition()` (C++, no parameters, travel to the FName `ExpeditionMain` inside the
  exe). A UE4SS hook cannot cancel a native call, so the start must be stopped earlier (idea: replace the
  `GetEdenCharacter` out value with nothing for those two calls, so `StartExpedition` is called on None and skipped),
  then the planet is loaded in the ship map instead. Needs the real launch to test.
- The test save has no hangar. The hangar is builder module 35 (`BP_Bld_re_hangar_sml_C`). A search over 4712
  spots (128-unit grid around the 38 connection points, four turns) with the map's own check (test brush,
  `HasBuilderBrushConnection`, `CheckIsNotOverlapping`) found no spot. Next: a save with a hangar made by playing.

## 2026-12-19: game over with two players (v91)

- Test (two windows, crew emptied by a test script, players killed with Health = 0 + `PlayerDies()`; `ApplyDamage`
  with no damage type did nothing): guest killed -> waits for a clone; host killed 12-15 s later -> "both players
  dead and no crew left -> the game's game over". The host gets the game's game over then the final report
  ("Rapport final du projet Genesis", map `ResultScreenMap`), and `Savegame2.sav` is deleted (restored from backup).
- The guest was only sent back to the main menu when the host opened the report map (6 s later), on a black death fade.
- v91: the host sends `over|1`; the guest writes "Fin de partie : les deux joueurs sont morts et aucun clone n'est
  disponible." in the HUD line used for the clone wait, and skips its death fade. Seen on the guest's screen.

## 2026-12-19: player 0 on the host replaced by the right player (v92)

- `p0.lua`: post hook on `GameplayStatics.GetPlayerCharacter`; the world context is the Blueprint asking; a rule per
  class (alien enemy, weapon holder, player without oxygen, nearest player). Its return value replaces the game's.
- The game asks ~2000 times a second (HUD, player, crew health bars): the hook only reads properties and caches the
  rule per class. A sample over 5 s: crew 4672, HUD 3504, player 2396, motion tracker 30, tutorial 42.
- First run included the crew: 57000 replacements a minute, all to turn crew health bars; taken out.
- Test: Arachnoid with the guest as enemy -> behaviour 1 (attack), guest 100 -> 0 in 6 s, promotion as usual. Egg nests
  (`BP_EggArachnoid01_C`) get the nearest player (25 a minute). No crash in three runs.
- Not exercised: humanoid alien tasks (none in the ship), airlocks, explosions, samples, weapon bursts.

## 2026-12-19: planet ground and sky on the guest, levels named like the host's (v93)

- `ULevelStreaming.CreateInstance(name)` (Blueprint-callable in 4.23) copies a streaming level (package, transform)
  under a chosen short name in the same folder. The guest now loads every level the host adds as: throwaway
  `LoadLevelInstance` (dropped before it loads) + `CreateInstance(host's instance name)` (`levels.load_named`).
  No instance counter to line up any more: the v90 skips (guest) and the 300 numbers used up per trip (host) are gone.
  The join import still uses the old counter alignment (unchanged, it works).
- The guest's counter can hand out the very name wanted, and a name can arrive twice: `load_named` first looks for a
  streaming level already holding that name and shows it (8 of 31 modules failed before that).
- The host told levels apart by position only: the planet ground and its sky sit at the same spot, and the planet sat
  where a ship module had been, so it was never sent. Keys are now "x,y,z|instance name"; on each map change the host
  forgets what the guests had (their new world has none of it).
- Test: two round trips in a row, guest connected all along; on the planet `PLANET_Hunanshang_Desert_LevelInstance_1`
  and `SKYBOX_..._LevelInstance_2` loaded and visible on the guest; back on the ship 31 modules, every name equal to
  the host's (99/99 over the run). Not seen with the guest's own eyes outside the shuttle (keys do not reach its window).
- The v92 hook (`p0.lua`) crashed the host on the way back (ntdll, as soon as `StopExpedition` ran): it read player
  pawns the map change was destroying. It now goes quiet for 30 s on `StartExpedition` / `StopExpedition` and for 10 s
  after any world change. With that, two round trips without a crash.

## 2026-12-19: first import with exact names (tried, not kept)

- Tried: the guest's first import of the ship (31 modules at the join) through `levels.load_named` instead of lining up
  its counter, so a guest could leave and join again without restarting its game. All 31 got the host's names, but the
  guest went back to the main menu one second later and crashed (ntdll only, no call stack).
- Not kept: the join import stays on the counter alignment (works; a second join still needs a restart of the guest's
  game). Difference with the trips, where `load_named` works: 31 throwaway copies + 31 instances in one tick, 11 s after
  the map arrived instead of 20. Next try: spread the import over several ticks.

## 2026-12-19: what the guest's loading screen waits for (v94)

- `tools/kismet.py ... dism` (memory offsets) is the mode to use when following an ubergraph: event stubs call
  `ExecuteUbergraph_X(N)` with in-memory offsets; the plain `dis` offsets stop matching after the first object refs.
- The only call that hides the loading screen in play is `PlayerHud.DisplayLoadingScreen(false)` in the character's
  `OnPlanetExpeditionBegin`; `InitializeHud` (from `CreatePlayerHud`) hides it when the HUD is made.
- `Eden_PlayerCharacter.ReceiveBeginPlay`: makes the HUD, then `GetCurrentGameMode`: on the ship it spawns the builder
  character and stops; otherwise (planet) it calls `DisplayLoadingScreen(true)` and ignores look and move input until
  `OnPlanetExpeditionBegin`. A client has no game mode, so the guest always takes the planet path, on the ship too, and
  nothing ever calls the end of it: that is the stuck loading screen and the frozen input (`inputfix.lua`).
- v94 (`reveal.lua`): the guest calls its HUD's `DisplayLoadingScreen(false)`; a loading-screen widget still shown
  after that is collapsed and removed as before. Test: two of three widgets hidden by the game's call, one removed by
  the fallback; guest in game and connected.

## 2026-12-20: alien samples with two players (v95)

- How the game does it: a dead alien's samples (biomass, clone, weapon, ammo, ability) come from
  `AlienCharacterCLASS.SpawnSamples` -> `AddSampleToSpawn` -> the game mode's `AddSampleToSpawn`: host only.
  `BP_SampleCLASS` actors do not replicate (`bReplicates` false): the guest saw none (3 samples on the host, 0 on the guest).
- The collector (`BP_Weapon_BioSucker`, inventory slot 5) is held with the right mouse button: the pressed
  `PC_SecondaryAction` event runs `ChangeCurrentEquipment(5)` and sets `SecondaryActionIsPressed`; the character's tick
  puts `LastSelectedSlot` back when the flag is false. While equipped it sweeps every frame (`CollectSamplesInReach`:
  sphere 150, 600 along the collector's own rotation) and calls `BeginCollectSample` on what it hits. Firing does nothing.
- Before v95: both input events of the right button reach our hooks together, so the host's copy of the guest
  equipped and dropped the collector at once (`slot=5` then back to 1, `IsUsingBiomassSucker` false).
- On the host the guest's first-person camera (which carries the arms and the collector) never follows the guest's
  pitch: guest looking 41 degrees down, its collector at +8 on the host, sweeping over samples on the floor.
- v95 (`samples.lua`, `actions.lua`): the host sends `smp|key|class|x|y|z` / `smp-|key` every second; the guest shows
  display copies (no physics, no collision, so its own collector cannot take them). The guest sends its real right
  button as `alt|1` / `alt|0`; the host equips slot 5, sets `SecondaryActionIsPressed`, and turns the guest's camera to
  its control rotation every 50 ms while held. Guest `slot|5` and slot swaps while held are ignored.
- v95 result (two windows, 3 samples spawned with `AddSampleToSpawn` 220 in front of the guest): the guest showed all 3;
  1 s after `alt|1` the host's samples were collected (they fly to the collector, the guest's copies go away), `alt|0`
  put the guest's last slot back. Seen in two runs. Biomass and samples credited to the ship not checked (test ship:
  `BiotankSpaceTransferData` 0); the real right button was not pressed (no hold tool: `alt|` sent by a test script).
- Test trap: a collected sample stays in `FindAllOf` (mesh hidden, moved) for a while: count by `BiomassMesh` visibility.

## 2026-12-20: guest "lost in space" at the join (v96)

- Owner's report: the joining player spawns in space. Guest's own pawn: `IsInOpenSpace`, `IsLostInSpace`,
  `IsInNoOxygenArea` true, gravity 0, camera spinning, while at the right spot in the ship (the host's copy: all false).
- Timeline (watch every 0.5 s): at the join the guest's pawn falls (no ship loaded on its side yet); 0.5 s later it is
  flagged. `UpdateCurrentPlayerModule` (started by the mod at the join since v56) calls `PlayerEntersNoOxygenArea(true)`
  when no module is under the player; the character's tick then runs `LostInSpace` (panic voice, HUD death, gravity 0,
  impulse, `bUsePawnControlRotation` false). Only on the guest's screen.
- Tried: no gravity and no walking until the ship is shown: one run good, one run the guest stuck at its spawn height
  with the server's copy stuck falling (the teleport trap again). Not kept.
- v96 (`initfix.lua`): the guest still falls as before (the server puts it back), but `UpdateCurrentPlayerModule` starts
  only 8 s after the import and once the pawn stands (not falling, above -2000). Safety net for a minute after: if it
  is still flagged lost, undo it (flags, `PlayerExitsNoOxygenArea`, gravity 1.5, camera control, walking).
- The loading screen can come back after the reveal (every character's `BeginPlay` takes the planet path on a client):
  `reveal.lua` watches for a minute and calls `DisplayLoadingScreen(false)` again (seen once, at t+20 s).
- v96 result: three joins in a row with the guest standing in the ship at the same spot on both sides (42,-312,98),
  no flag, no loading screen left; the safety net never had to act.

## 2026-12-20: airlocks with two players (v97)

- The test ship has no airlock, and building does not make one: a corridor built at an open end through the guest's
  `build|` (map check passed, 1 energy paid) gave a corridor and a glass divider, no airlock. The only airlock is the
  construction airlock (`BP_ConstructionAirlock` -> level `re_ConstructionAirlock` with `BP_AirlockCLASS`), placed by
  `Genesis_GameState.SpawnAirlockAt(position, rotation)`, which only the exe calls (probably when docking with another
  ship). Spawned by a test script, it is removed by the game about 2 minutes later; with a player inside, that player
  is thrown into space (host: lost in space, oxygen 1 -> 0 in 5 s, died).
- The level is sent to the guest like any new ship piece (`lvl|`) and dropped with the host's.
- The airlock's Blueprint runs on both machines (its doors are triggered by overlaps of either pawn).
  `Decompress` / `Compress` call `GetEdenCharacter` = player 0: on the host the v92 rule already picks the player
  in the airlock; on the guest, player 0 is the guest. Test (host in the airlock, `Decompress` on both sides as when
  the host's pawn touches the outer door): the guest, in the middle of the ship, got `IsInNoOxygenArea` and the mask.
- v97 (`p0.lua`): the `GetPlayerCharacter` hook also runs on the guest, for airlocks only, with every player pawn
  (the host's has no controller there). Same test: on the guest the host's copy gets the no-oxygen state, the guest
  stays at oxygen 1, no mask; host side unchanged (its oxygen ran down in the airlock as in the game).
- Not tested: walking through the doors (the outer door did not open for a pawn pushed with AddMovementInput), the
  guest itself going out, a real boarding. The airlock's own rotation at a corridor end: yaw +90 puts the outer door
  on the space side at a -Y end.

## 2026-12-20: explosions with two players (v98)

- `BP_Explosion_CLASS` (grenades, MiniRak, Magmanon, alien and robot explosions): damage with
  `ApplyRadialDamageWithFalloff` only when `HasAuthority`, so on the host, and it reaches every pawn. The MiniRak
  explosion next to an energy barrier hurts only `GetEdenCharacter` (player 0): the v92 rule gives the nearest player
  (with both players in range only one is hurt; left as is). Camera shake: `PlayWorldCameraShake` (every local camera
  in range).
- Test before v98 (grenade explosion spawned 150 in front of the guest on the host): guest 100 -> -140, death and
  promotion as usual, but the explosion actor does not replicate (`bReplicates` false): the guest saw and heard nothing.
- v98 (`expl.lua`): the host polls `BP_Explosion_CLASS_C` every 250 ms and sends `expl|class|x|y|z|yaw` once per new
  explosion; the guest spawns the same class there with `BaseDamage`, `MinimumDamage` and both radii at 0 and no damage
  over time (an actor spawned on the guest has authority there and would run its own damage).
- v98 result: grenade and MiniRak explosions shown on the guest at the host's spot (particles `P_Explosive3` active,
  fire and smoke seen on the guest's screen with its camera shaking); the guest's health unchanged by its copies.
- Not checked: sound heard on the guest (no audio capture), a real thrown grenade or MiniRak shot, damage over time
  explosions (poison cloud, acid).

## 2026-12-20: guest frozen after the join (v99), lichens with two players

- Seen while testing lichens: after the join the guest stayed in the air at its join spot (its copy on the host stuck
  falling). On the guest: `IsMoveInputIgnored` and `IsLookInputIgnored` true, and the CharacterMovement component no
  longer ticking. It happens about 18 s after the reveal, together with the loading screen coming back (v96): the
  game's planet-start path ignores input; the ship path never undoes it on a client.
- v99 (`reveal.lua`): for the first minute after the reveal, the guest's own pawn gets `ResetIgnoreInputFlags` and
  `SetComponentTickEnabled(true)` on its movement whenever they are off. Test: log "input ignored=true movement
  frozen=true (t+18 s) -> undone", guest on the floor, walks with the keyboard.
- Portare lichen (teleports the player who steps on it to another grown lichen): it uses `GetEdenCharacter` and runs
  on each side for its own player. Test (two lichens on each side, guest walks into one with the keyboard): guest
  teleported to the other lichen on its side, the host sees it arrive there, the host is not moved. No change needed.
- Gust lichen (alien ability recharge): `GetEdenCharacter` too, local to each player; not tested.
- Trap (tests): `AddMovementInput` and `K2_SetActorLocation` from a hot script hardly move the guest (server
  corrections); hold the real key in the guest window instead.

## 2026-12-20: joining a host whose ship differs from the guest's save (v100)

- Owner's new save with a hangar (46 ship pieces; backup in `<test copy>\_backup_saves_hangar_20261220`). The guest
  was dropped back to the main menu ~1 s after loading the host's ship, then crashed (the guest flow kept going on the
  menu world). Every earlier test used host and guest copies of the same save.
- Cause: the server drops a client that shows a level the host does not have. Level instance names come from a
  per-process counter; the guest's own save had left it at 32, the host's ship starts at 47. The counter alignment
  meant for this (v39) never ran: `first and first:match(...)` keeps only the first capture, so the wanted number was
  always nil; and its reading of the number (`WorldAsset`) returns nothing (`GetWorldAssetPackageFName` works).
  Loading one level the host lacks, even far away, was enough to get dropped.
- Tried and dropped: the v93 exact-name load (`CreateInstance`) for the whole ship: 46 loads and drops in one frame
  crashed the guest; spread out, the throwaway sources still got the guest dropped.
- v100 (`levels.lua`, `auto.lua`, `reveal.lua`): the guest loads throwaway copies of a small piece far below the ship,
  hidden at once (a level never shown is never reported to the server), one per 100 ms, until its counter reaches
  the host's first number; then the host's pieces load one per 100 ms under the same names; the throwaways are dropped
  at the end. The reveal waits for the import and never shows the throwaways. The debug listing after the import is
  gone (it hung the guest).
- Result: 15 throwaways, 46/46 pieces with the host's names, guest stays in the ship, hangar terminal and screen there.
- Limit: a guest counter already past the host's first number (guest's save bigger than the host's ship) is not
  handled yet: the names would differ.
- First look at the real launch (host alone, hangar terminal): "Terminal de hangar" lists the planets of the current
  system (Taikonu, Rarliti, Laischro, Salarut), the danger, the resources to harvest and "Lancer le récolteur", which
  starts a countdown of ~7 s. Nobody was aboard and no crew was assigned: when it ended the shuttle state went to
  `CurrentHarvesterStatus=2`, `ExpeditionState=2` (crew-less harvest, no travel, no `StartExpedition`). The player
  launch needs crew aboard and the player in the shuttle (`PlayerJoinDetection` overlap) before the countdown ends:
  next test, with the host walked into the shuttle first.
- Real launch with two players (2026-12-20, hangar save, no mod change needed): the player only counts as aboard
  once inside the shuttle's `PlayerJoinDetection` box. `K2_TeleportTo` into the shuttle is refused by collision
  (player stays outside), `K2_SetActorLocation(..., teleport=true)` to (-13150,-1150,160) sets `IsPlayerOnBoard=true`.
  With the host aboard and no crew assigned, `BP_hangarBuilder_C:BeginCountdown()` (same as the terminal button) ran the
  ~9 s countdown, then `StartExpedition`: host and guest both travelled to `ExpeditionMain` (v89 ClientTravel), the
  guest was not in the shuttle and followed anyway, both stood in the landed shuttle. Back with the shuttle's
  "Retour au vaisseau-mère" terminal (`BP_HarvesterTerminal_C`, "Lancer le récolteur", 7 s countdown): both back in
  the ship in ~2 s, 46 ship pieces rebuilt, no drop, no crash. Note: this save has aliens near the hangar, they killed
  the host once (promoted to a crew member as usual).

## 2026-12-20: one player on the planet, the other aboard (v101, away.lua)

- With a guest connected, the host's shuttle trip no longer moves the whole server: `away.lua` (host) skips the game's
  `StartExpedition` / `StopExpedition` and loads the planet far away in the ship map instead (prototype of 2026-12-19).
- Skipping the trip calls: `BP_Harvester` asks for player 0 (`GetEdenCharacter` -> `GetPlayerCharacter(self, 0)`)
  to call them. `p0.lua` now answers with the shuttle itself while `_G.AWAY_BLOCK[shuttle]` runs: the cast to
  `Eden_PlayerCharacter_C` fails, the calls land on None and are skipped.
  - Way down: armed by a hook on `TakeDefensesAndKillAliensInsideHarvester` (it runs just before those calls).
  - Way back: the landed shuttle's terminal calls `HarvesterLaunchActivatedOnPlanet` on the first `BP_Harvester`
    found; 14 s later the shuttle asks for player 0 (before `TakeDefenses`), `StopExpedition` 2 s after. Armed by
    a hook on `HarvesterLaunchActivatedOnPlanet`, every shuttle blocked 25 s, host brought back after 13 s.
- Which planet: the game sets `GameInstance.ExpeditionPlanet` (SunX, SunY, Planet) at launch. The galaxy planet's
  `PlanetMapId`, `ZoneId`, `SunMapId` are big random numbers taken modulo the sizes of the expedition game mode's
  `Planets` table (`PlanetMapName`, `LandingZones[].Location`, `SunMaps`). Checked against the real trip of the
  same day: Taikonu 4022 % 6 -> `PLANET_Dessert`, 26657 % 3 -> third zone (112037,94526,-10046), pink sky. Ground
  and sky are placed at minus the landing zone, `ExpeditionMain` at the base (600000,0,0).
- The planet's actors ask `GetCurrentGameMode` at BeginPlay and took the ship branch: the landed shuttle's
  terminal registered as a ship terminal without a module (no power, dark screen, no "[E]"). While a trip is on, a
  hook answers "not on the ship" for anything far away and for the `HarvesterTerminal_C` widget: the terminal
  shows "Retour au vaisseau-mère" and its launch button, as on the real planet.
- Coming back from the terminal, the view stayed on the dropped terminal's camera (grey noise): `M.up` first calls
  the game's `MoveAwayFromCurrentInteraction(true, false)`, waits 1.5 s, then moves the host.
- Test (two windows, hangar save, Taikonu): planet loaded in ~1 s, host in the landed shuttle, desert ground and
  pink sky seen outside; guest still in the ship, connected, planet levels loaded on its side under the host's
  names. Way back through the shuttle terminal: host in the ship's shuttle, normal view, walks; planet levels dropped
  on both sides; no travel, no crash.
- Traps met: nested `ForEach` (galaxy SunSystems > Planets) crashed the host inside UE4SS; indexing the game mode's
  `Planets` array returned garbage (read it with `ForEach`); `os.clock()` is CPU time, use `os.time()`;
  `PrepareHarvesterLaunch(i)` is what the terminal does (the hangar tick then starts the countdown when manned).
- This hangar save destroys some ship pieces on its own ~2-4 min after loading (deposit module, corridors swapped for
  construction airlocks; `LastModuleDestructionTime` set), with or without a trip: the game's event, not the mod.
- Not done yet (v101): the guest going down (done in v102); crew, resources, aliens and cargo of the expedition game
  mode; the ship shuttle's cargo on return.

## 2026-12-20: the guest goes down too (v102, away.lua)

- Whoever stands in the ship's shuttle at takeoff goes down: host, guest or both. The shuttle's `PlayerJoinDetection`
  box marks any `Eden_PlayerCharacter_C` as aboard (the server's copy of the guest counts).
- Moving the guest: the host sends `away|go|x|y|z` (down) or `away|back|x|y|z`; the guest waits until its copy of
  the landed shuttle is there (+3 s), moves itself (`K2_SetActorLocation`, teleport), answers `away|at|x|y|z`, and
  the host moves the server's copy to the same spot. Both sides move, as a Portare lichen does; no stuck pawn.
- The guest's landed-shuttle terminal: the guest also hooks `GetCurrentGameMode` (far actors and the terminal widget
  hear "not on the ship" while it is down) and `HarvesterLaunchActivatedOnPlanet` (sends `away|launch`; the host
  calls the same function on its landed shuttle, which runs the host's way back). The guest's own shuttle copies get
  no player 0 around their trip calls (`_G.AWAY_BLOCK`, p0 hook on the guest too).
- Ship shuttle reset to status 0 (docked, idle) instead of 4: with 4 the hangar waited for "espace de dépôt requis"
  and the shuttle, not in 0/1/5, did not mark players stepping in as aboard, so it never left again.
- Tests (two windows, hangar save, Taikonu): guest alone down while the host stays aboard, the guest's terminal shows
  "Retour au vaisseau-mère", its launch brings it back to the ship's shuttle, it walks into the hangar and sees the
  host. Then both down together (host and guest in the landed shuttle), back from the host's terminal, both in the
  ship's shuttle, the host sees the guest's body. No crash.
- Test trap: a player already inside the shuttle's box when it becomes idle is not marked aboard (begin overlap only):
  step out and back in before `PrepareHarvesterLaunch`. The hangar crew assigned to the shuttle must be in it too
  (`CheckIfHarvesterIsManned`), else the launch aborts back to status 0.
- What a real expedition holds (solo trip, actor count after 1 min, ExpeditionMain): `PlantExpeditionGameMode_C`,
  `PlanetExpeditionGameState_C`, one `CrewPilotCharacter_C` + `CrewPlanetController_C` (the hangar's crew member,
  spawned by the game mode's `SpawnCrew` from `GameInstance.CrewData` at the shuttle's guard points), a C++
  `PlanetSite` (radius 3000, `SpawnPattern_Easy`, disabled) with six `BP_GroundAlienSpawner_C` (C++ `AlienSpawner`,
  `AlienId` 19 here, 0 aliens to spawn yet) spawned at runtime, ~120 `BP_DesertRocks*_Vege_*` (surface decoration,
  `BP_PlanetsSurfaceCLASS`), the shuttle's turret, sample collector, deposits and racks (level actors, also there in
  away mode). Idle in the shuttle for 4 min: no alien came (the site stays disabled until something starts it).
- Trap: reading `GameInstance.CrewData` fields from Lua failed (`Xp` property mapped wrong); read crew elsewhere.
- Correction (later run, below): nothing came because the expedition had not begun: the planet starts on a key press.

## 2026-12-20: the planet filled in away mode (v103, fill.lua)

- A real expedition only begins on a key press after landing (round intro poster, "PRÊT"): `Eden_PlayerCharacter`
  input calls `PlantExpeditionGameMode.BeginExpedition`. Then the crew's `OnPlanetExpeditionBegin`, the shuttle's
  `OnExpeditionBeginHarvester`; 10 s later the intruder alarm and `BP_SiteCLASS.OnExpeditionStarted` (sites: wrecks,
  monoliths...); 17 s later the crew `SetToHarvestAfterLoad` and `GameModeExpedition.SetSpawningState(true)`.
- After the start (solo real trip, Taikonu): 8 `BP_ChemicalResource_C` and 2 `BP_MetalResource_C` 900-2500 from the
  shuttle, 6 `AlienCrawlerNasty01_C` from the six ground spawners, the turret shooting them. The resources are made
  by the C++ part of the expedition game mode (`GameModeExpedition`: `ResourceBlueprints` Metal, Chemical, Radiation,
  Plant; `MinDistResources`/`MaxDistResources`), one per unit of the galaxy planet's `ElementsToHarvest`
  ({ElementId, Amount}; Taikonu: element 1 x2, element 7 x8), the Blueprint picked by the element's type
  (`EnergyLibrary.ReturnElementFromID`: 1 metal "Structure, Câble...", 2 chemical "Poudre à canon, Batterie...",
  3 radiation, 4 plants).
- A harvested resource (`BP_PlanetResourceCLASS.OnResourceHarvested`) goes to `GameModeExpedition.AddElementToCargo`
  then `PlantExpeditionGameMode.AddElementToHarvester`: neither exists in the ship map.
- v103 (`fill.lua`, host): once the planet is down, 10 s later one resource per unit around the landed shuttle,
  900-2500 away, on the ground found by `KismetSystemLibrary.LineTraceSingle` (ElementID set before spawning ends);
  from 20 s, every 75 s, two of the planet's aliens (`AlienIDs`, else the game mode's fallback list for its danger)
  3000 away with `AlienLibrary.SpawnAlien`, at most 6 alive. Resources are not replicated: the guest shows copies
  (`res+|class|x|y|z|element|yaw`), dropped when the host's one is gone (`res-|x|y|z`). On the way back the resources
  are destroyed (`res-|all`) and live aliens killed the game's way and hidden.
- Test (two windows, both down to Taikonu): "10 resources around the landed shuttle" (rocks with yellow ore and blue
  crystals seen next to the shuttle), the guest's 10 copies, a wave of 2 aliens (1 seen far away on the guest). Way
  back: 0 resources and 0 live aliens left on both sides, no crash.
- `ResetHarvester` puts the ship shuttle back to status 4: status 0 is now set after it.
- Not done: harvesting adds nothing to a cargo yet, the guest's copies cannot be harvested, no crew pilot on the
  planet, no intro/"PRÊT" step, no sites (wrecks...).

## 2026-12-20: harvesting in away mode (v104), sites written (tested 2026-12-22, below)

- Harvest: a player empties a rock with the sample collector's beam (right button; the guest's beam runs on the host
  through `alt|`). At 0 health the game's OnResourceHarvested needs the expedition game mode, so `fill.lua` does
  `AddCargo` on the ship's shuttle and hides the crystal on both sides. Tested (two windows, Taikonu): host harvest
  (shuttle space 10 -> 9), guest harvest (9 -> 8), back aboard the shuttle stays in status 4 and the hangar unloads
  the crates (space back to 10/10, structure stock 2 -> 3), no crash.
- `GalaxyBlueprintFunctionLibrary.HarvestElement` returned false: the planet keeps its amounts (to check on a real trip).
- Sites: a planet's `ItemsToHarvest` (struct Item: Category, ItemId, Tier) are the site loot. Site Blueprints
  (BP_SiteCLASS): 30 s scan while player 0 is near, then `SpawnPickup` (scheme pickup by category), used with E ->
  `GameInstance.UpdateScheme`. Code written in `fill.lua` (`site+|`, `pick|`, `pkp-|`, p0 rule for BP_SiteCLASS_C),
  tested on 2026-12-22 (next section).
- Trap: `LoadAsset` + `ForEachProperty` on BP_DefaultPlanetSiteSet froze the host; read data assets offline.

## 2026-12-22: planet sites tested (v104), schemes shared with the guest (v105)

- Test (two windows on one PC, hangar save, both players down). Laischro (3,3,3): satellite with a harvester upgrade
  (cat 38 id 4) and shipwreck with an element location (cat 32 id 9), same spots on both sides. Host at one site and
  guest at the other at the same time: both 30 s scans run to the end, "Analyse du site 20%...100%" on the guest's HUD.
- Pick up with the real E key. Host: scheme unlocked, the guest's site marked as taken. Guest (walked there with the
  real key): `pick|` reaches the host, scheme unlocked on both sides with the game's card, copy marked collected.
- Way back: both in the ship's shuttle, 0 sites, pickups or resources left on both sides, no crash.
- Gap found: a scheme taken by the host stayed locked on the guest. v105: on `pkp-|` the guest calls the game's
  `UpdateScheme` unless it used its own copy (transmissions, cat 22 and 36, left out: they do not use UpdateScheme).
- v105 test on Salarut (3,3,1), fresh start of both windows, shipwreck with a weapon (cat 1 id 18): the host picks it
  with E, the guest logs "scheme cat 1 id 18 unlocked here" and both screens show the "Nouvelle arme" card (scan
  advanced by script here, the full 30 s having been checked on Laischro). Lost supplies site seen too, one run before.
- Not tested: a player using a pickup the other one scanned. The guest's copy only scans for the guest, so a site
  scanned by the host alone shows no pickup on the guest until the guest scans it too.
- Launch by script: `hb.NextHarvesterPlanetIndexDest = i` then `hb.Harvester:PrepareHarvesterLaunch(i)` (it is on the
  shuttle, not on the hangar). With crew assigned but not aboard, `CheckIfHarvesterIsManned` is false and the launch
  never starts or aborts: the tests emptied `hb.WorkstationComponent.AssignedCrew` with a player aboard.
- Trap: `package.loaded[x] = nil` + `require` in a hot script gives the old module back; use `loadfile` on the script.
- Trap: a short teleport of the guest (`away|at|`) can be undone by the server: walk with the real key.
- Trap (tests): destroyed actors still show up in `FindAllOf` for some seconds (until garbage collection): count what is
  left on the guest ~20 s after the way back, not at once.

## 2026-12-22: the crew harvests on the planet, the landed hatch opens (v106, pilot.lua)

- The real trip: `PlantExpeditionGameMode.SpawnCrew` makes one `CrewPilotCharacter_C` per crew member at the landed
  shuttle's `AI_PoiHarvesterGuard1..4` (+90), `InitializeCrewCharacter`, `Job = 3`, `UpdateCrewSuit`; 17 s after the
  start `SetToHarvestAfterLoad`, then its behaviour tree works alone (0.3 of a rock per drill cycle, 3 XP each).
- In the ship map the tree runs as it is, navigation included (the navmesh covers the far-away planet a few seconds
  after landing). Only `BTT_FindRessource.FindBestResource` fails: it needs the expedition game state and the game
  mode's `AllResources`. A hook sets its two out values: nearest of `fill.lua`'s resources, preferred element first,
  none once the cargo is full. Emptied rocks were already counted by `fill.lua` (health <= 0 -> `AddCargo`).
- The crew member stays in the ship's shuttle, hidden, not damageable, not moving; on return it takes the pilot's
  health and XP, or dies there if the pilot died (`SetCharacterDead`, `StartDestroyDelay(30)`, `OnDeath`).
- `body.lua` now lists `CrewMainCharacterCLASS_C` (parent of both classes), so the guest sees the pilot's looks.
- Found on the way: the landed shuttle's hatch stayed shut in away mode since v101 (the pilot walked into it; the tests
  always teleported the players out). `OpenHarvesterHatchInstant` on the host and on the guest's copy.
- `GetXP` / `SetXP` / `SetCrewId` are on the character itself (`CrewCharacter` in the disassembly is the parent class).
- Tests (two windows, host down to Laischro, guest aboard), no crash:
  - the pilot walks out, harvests (shuttle space 10 -> 9 -> 8), gains XP, fights or flees the aliens;
  - while down, the hidden crew member aboard is not damageable and not moving;
  - back alive: Estrada visible, damageable and walking again, health 94 and XP 82 -> 124 taken from the pilot;
  - pilot killed on the planet: the crew member aboard dies the game's way, 3 crew left, none assigned to the hangar.
- Limit: the guest sees the pilot walk, not its animation or harvest beam.

## 2026-12-22: stowaway alien in the cargo (v107)

- The game's rule, read in the disassembly: `BP_Harvester.AddElementToCargo` calls `CheckIfAlienGetsIntoCargo(Planet.AlienIDs,
  difficulty setting 14)`: the planet's aliens shuffled, each one with that chance, and only an alien of type 3 or
  reproduction type 3 hides in the crate (`AddCargo`'s AlienID). When the hangar unloads the crate into the ship,
  `DepositComponent.AddDepositCrate` (authority only) rolls again with difficulty setting 16 and spawns that alien on
  the crate (`AlienLibrary.SpawnAlien`). Nothing to do there: only `fill.lua`'s `AddCargo(el, -1)` lacked the ID.
- v107: `fill.lua` rolls the first part itself (struct fields of `GetAlienDataFromID` read by name prefix, they carry
  a GUID suffix) and passes the ID to `AddCargo`. `M.stow_prob` overrides the chance for tests.
- Test (two windows, hangar save, in the ship): settings 14 = 0.5 and 16 = 0.333 on this save; alien 24
  (AlienCrawlerCreepy02, type 3) picked; the shuttle's crates hold `AlienId 24`. The ship's storage was full ("1 espace
  de dépôt requis", the game waits for room, normal), so `AddDepositCrate` was called by script on the greenhouse's
  free slot six times: 3 crawlers came out (second roll), seen on the guest at the same spots, no crash.
- Not tested: the whole thing on a real harvest down on a planet with storage room (same function, called from `collect`).
- Trap: `AddDepositCrate` from Lua takes (CargoItem, slot); (slot, CargoItem) fails with `push_structproperty`.

## 2026-12-22: harvest line and a real trip with stowaways (v108)

- The game's harvest by a player (`BP_PlanetResourceCLASS` ubergraph, `OnResourceHarvested`) uses difficulty setting
  15 for the stowaway roll (14 is `BP_Harvester.AddElementToCargo`, the shuttle's unmanned harvest): v108 uses 15.
- Its "HUD line" is `PlayerLibrary.AddSampleCollectorLog(7, element)`: a line in the sample collector's screen
  ("Journal de bord"), written only if player 0 holds the collector and is using it. v108 calls it on the host after
  `AddCargo` and on the guest on `res-|` (copies now keep their element ID): each player sees it only while harvesting.
- Real trip test (two windows, hangar save, host down to Laischro, guest aboard, `fill.stow_prob = 1` by hot script):
  the host emptied two rocks with the real right button: "Uranium" twice in the collector's log, shuttle space
  10 -> 9 -> 8, stowaways 19 and 25. Way back from the landed shuttle: shuttle status 4, the hangar unloaded both
  crates into the deposit module (`0/19`, `0/25`), and both aliens came out in the ship near the hangar
  (AlienCrawlerNasty01 = 19, Tier1Spore = 25), also seen on the guest. Pilot back alive. No crash.
- Not checked: the line on the guest's own collector (the guest stayed aboard; same call, no error logged).
- Seen and not fixed: the crew pilot stayed in the landed shuttle for 10 min this time (`SetToHarvestAfterLoad` called
  again did nothing; in v106 it walked out after ~80 s). The host stood next to it at landing; to look into.
- Test helpers: the host walks with the real Z key (AZERTY; W does nothing); the landed shuttle's way in and out is
  straight along x = 600021 (hatch towards +Y); `HarvesterLaunchActivatedOnPlanet()` on the landed shuttle with the
  host aboard starts the way back.

## 2026-12-22: the pilot seen from the guest, loading screen on the planet (v109)

- Pilot stuck in the landed shuttle (v108): not reproduced in three later trips (it walked out after ~20 s each time,
  fled the aliens when they came, harvested). A pilot still at its spawn 45 s after landing is now logged with its
  state (panic, stand-by, full, dead, nearest alien) to catch the cause.
- The pilot's states (CrewPilotCharacter / CrewPlanetController): 0 normal, 1 stand-by, 2 harvester full; `IsPanic`
  while aliens are close (it runs away, comes back).
- Guest view of the pilot (it only replicates once the guest is down there: net cull distance):
  - walk: its HumanoidsAnimBP got no speed on the guest; `body.lua` feeds `Speed`, `Direction`, `IsMoving` from its
    moves every 100 ms, as for the players' bodies (shared `step`);
  - harvesting: the host sends `pil|x|y|1|rx|ry` (rock's spot) or `pil|x|y|0` when `IsHarvesting` changes; the guest
    sets the copy's `ResourceTarget` to its copy of that rock and calls `UpdateCollectorBeam(true)` (beam seen: pink
    line to the rock), and plays `mon_ressourceDrilling02` with the engine's `Montage_Play` (the game's
    `PlayCustomNPCAnimMontage` returned fine but played nothing on the copy). Logged "playing true".
- Loading screen on the guest after it went down alone (`away|go`): the host's pawn and the pilot come back in range
  and their BeginPlay on the client takes the planet path again (loading screen up). `reveal.lua`'s watch is now
  re-armed on `away|go` and kept as long as the guest is on a planet; past its first minute it only resets ignored
  input together with a loading screen it hides.
- Tests (two windows, hangar save, Laischro): host down alone, then `away|go` sent to the guest by hot script; guest
  log: speed 141-473 while walking, "copy harvesting, beam true, drilling true playing true", no loading screen,
  watch running 90 s without a false alarm. No crash. Not checked: the guest coming back while the watch runs.
- Test traps: the host walks with Z (AZERTY); a player already inside the shuttle's box is not counted aboard (step
  out to x = -11800 and back); placing the guest in the ship's shuttle by script made the launch abort.

## 2026-12-22: rogues with two players, what a guest keeps (v110)

- Rogues (humanoid aliens, `AlienCharacterHumanoid_C`): spawned with `AlienLibrary.SpawnAlien` (ids 61 and 62 are
  the rogue captains in `GameState.SpawnRogueCaptain`; 62 gave `AlienHumanoidRTMechanicCaptain_C`, 300 hp).
  - They hit and killed the guest (80 -> 30 -> 10 -> dead, grenade explosions shown on the guest), the guest came
    back as a promoted crew member (Faber, then Hopkins).
  - The guest sees them at the host's spots (positions match), and dead ones gone.
  - Guest shots (fire|1, 8 clicks) took a rogue captain from 300 hp to dead in 6 s.
  - Rogue mechanics rebuilt corridors as construction airlocks; the guest got the pieces (`levels`).
  - Nothing to fix. Their health is not copied to the guest (100 there, 10 on the host): nothing on screen shows it.
- What the game saves for a player (`Eden_PlayerCharacter.GetSaveDataBP`, player 0 only): position, rotation, name,
  clone id, sex, weapons, PlayerState (ammo, weapon rack, suit upgrades, kits), turret ammo, barrier health, clone
  tier, alien ability, health, oxygen. The ship, crew, research (`Genesis_GameInstance.GetSaveGameData`: unlocked
  schemes, turrets, ammo packs) and ammo pool are the host's and already in its save.
- Rule (v110, `guests.lua`): a guest keeps its clone identity (name, clone id, sex, tier, ability) and its health.
  - The guest makes an id once (`guest_id.txt` in its mod folder) and sends `gid|id` when its join is over.
  - The host writes every known guest every 30 s into `guests_save.txt` (its mod folder), and gives a returning
    guest its clone back with the game's `SetPlayerInitValues` (as at a promotion), then its health.
  - Not kept: weapons (the guest gets the host's at each join), position. Records are not tied to a host save.
- Trap: writing `CurrentName` (Text) from Lua froze the host (log stopped, process alive). The setter takes `FText(name)`.
- Trap (tests): `GameplayStatics.ApplyDamage(guest, 500)` did nothing.
- Test (two windows, restarted between): first join "new guest"; clone set to Testeur / 3 / tier 2 / 64 hp;
  saved; after a restart "guest back as Testeur (female true, tier 2, hp 64)", guest's own health bar 64. No crash.
  Not checked: a real promotion saved and given back (same fields), two guests at once.

## 2026-12-22: doors, galaxy terminal and hyperjump from the guest (v111)

- Doors: all 12 `BP_Doors_CLASS_C` of the test ship (all `BP_DoorSide2Steps`, built modules included) have the same
  initialised and open state on both sides. No turbolift or arc door in this ship: not checked.
- Galaxy terminal (`BP_GalaxyScreen` at the bridge, widget `GalaxyTerminal`): the guest uses it with E, sees the
  host's galaxy (copied since v79) and its ship, picks a cell (its screen's `SelectedGalaxyPosition` follows).
- HYPERVOYAGE: `GalaxyTerminal` calls the bridge builder's `CheckAndInitiateSpaceTravel(1, SelectedGalaxyPosition)`
  (abort: `AbortSpaceTravelCountdown`). On the guest that only ran its own copy. v111 (`paint.lua`, as the tractor
  beam in v77): the guest hooks both while its `GalaxyTerminal` is focused and sends `hj|x|y` / `hj|abort`; the host
  calls the same on its builder.
- Test (two windows): ship at 3,3, hyperdrive range 1, guest picked 3,4 and clicked HYPERVOYAGE -> `hj|3|4`, host
  engine status 3 (countdown), the guest saw the jump effect; ~25 s later both ships at 3,4 (`gxp|`). No crash.
- Left: the guest's `HyperdriveCharge` stays its own (0.67 vs 1.0 on the host): its charge bar can be wrong
  (`IsHyperdriveCharged` matched). The guest's own local call still runs (it may take the travel cost from its copy
  of the storage, replaced by the host's numbers). Abort not clicked. The sky after the jump not compared.

## 2026-12-22: choosing and naming the game to host (v112, owner's request)

- The game has one run slot: `SaveGames/Savegame2.sav` (C++, `%sSaveGames/%s.sav`), "Continue"
  (`MainMenuGameMode.ContinueGame`: ResetGameInstance, OpenLevel LoadGame) always loads it; a new game replaces it.
- Native save on demand: `GenesisGameState.SaveGame()` (with `CanSaveGame()`) rewrote `Savegame2.sav` at once, no
  crash. The save folder from Lua: `KismetSystemLibrary.GetProjectSavedDirectory()` (follows `-saveddirsuffix`).
- v112 (`saves.lua`): one copy per game, `CoopSave_<n>.sav`, and an index `CoopSaves.txt` (`current|n`, `n|date|name`),
  next to the run slot.
  - Main menu shown: the run slot is copied into the current game's copy (dated). Run slot gone (game over): that
    game leaves the list. The game's own new game (hook on `StartNewGame`) makes the next save another game.
  - HÉBERGER with two games or more: one entry per game under the buttons ("name - date"); the picked copy goes into
    the run slot, then Continue and the host flow as before. One game: as before.
  - Pause menu (host or solo, `GamePause_C`, list `ButtonList_Main`): a name box and "SAUVEGARDER (CO-OP)": the game's
    native save, then the copy, kept under that name.
- Test (host window): pause menu entries shown; typed "alpha un" and saved -> "game 1 saved as 'alpha un'". With a
  second game (an October save named "beta deux"): HÉBERGER listed both, "beta deux" picked -> run slot replaced,
  host flow on a 31-level ship (game 1 has 46). Self-check of the index logic: `tools/test_saves.py`.
- Not checked: a real new game through the game's own button, a game over dropping a game, the guest joining a game
  picked this way (nothing differs for it), the guest's pause menu (no entry there on purpose).
- Shortcuts: no back button in the list; no gap above "SAUVEGARDER (CO-OP)" in the pause menu.

## 2026-12-22: leftovers and DLC (v113)

- Hyperdrive charge: the bridge's `HyperdriveCharge` and `IsHyperdriveCharged` go with the ship numbers (`stat|`, key
  `hc`, thousandths) and are written on the guest's bridge. Checked: same values on both sides (0, charged).
- Game list under HÉBERGER: a RETOUR entry removes the list; HÉBERGER opens it again; picking a game still works
  (game 1 picked after a back and a reopen, 46 levels exported). Entries get a new widget name each time.
- Pause menu: 25 px above "SAUVEGARDER (CO-OP)" (seen on screen).
- DLC: `GenesisGameInstance.HasDLC(id)`; the ids in use are the corporations' `DLCID` (`MetaGameLibrary.
  ReturnCorporationDataFromID`: -1, 0, 1 on this build). The test copy has none (ids 0..5 all false).
  - The guest sends `dlc|<ids>` with its id at the join; the host compares with its own and, when the guest lacks one,
    shows a note on its screen and sends `dlcw|<ids>` so the guest shows it too.
  - Test: host made to claim DLC 1 in a hot script, guest sent `dlc|`: the note showed in both windows.
  - The HUD's log line was rewritten at once (note never seen): the note is now our own TextBlock in the HUD's root
    Overlay, removed after 20 s.
- Not checked: what a missing DLC really breaks for a guest (no DLC owned here).

## 2026-12-22: orders from the guest's production terminals (v114)

- Found: the clone lab, alien research, medical research and greenhouse terminals (`HUD/TerminalWidgets/*Terminal`)
  call `Add...ToProduction(item)` on their module's builder (`BP_clonelabBuilder`, `BP_AlienResearchBuilder`,
  `BP_MedicalResearchBuilder`, `BP_greenhouseBuilder`); the item is {Category, ItemId, Tier, Amount, Position}
  (clone: category 2 male / 3 female, amount -1; plant: category 12, amount 0). Nothing relayed them: a guest's order
  only changed the guest's copy.
- v114 (`prod.lua`): the guest hooks the four functions (each once its class is loaded) and sends
  `prod|kind|builder location|cat|id|tier|amount`; the host calls the same function on its builder at that spot
  (costs checked and paid there). The state comes back through v75 (`poi|`, `plt|`).
- Test (two windows, hangar save): the guest's builder called by a hot script (the same call its terminal makes):
  - greenhouse, plant 1: the host planted (young plant) and the guest got the plant 2 s later, twice;
  - clone lab: the host ran the order and refused it (success false: no biomass, this ship has no biomass tank;
    `AddBiomass(500)` kept 0). Same answer as the game gives.
- Not checked: a real click in the terminal screens, the research terminals (no such modules in the test ship),
  a clone that succeeds.
- Trap (tests): a greenhouse order leaves `CurrentProductions` at once (a planter takes it): check the plants.

## 2026-12-22: the other terminals (v115)

- Survey of `HUD/TerminalWidgets`: what each terminal calls on game objects.
  - Already relayed: galaxy (v111), tractor beam (v77), hangar (away.lua), the four production terminals (v114).
  - New in v115 (`prod.lua`): workshop `AddNewProduction(item)`, refinery `SetPreferedAutoRefineryElement(id)`,
    security gate `ToggleSecurityGate()` / `ChangeAutoCloseState()`. The refinery and gate kinds are sent only while
    their terminal widget is in use (`IsScreenWidgetFocused`): the game may call them by itself.
  - Crew assignment terminal: `Eden_PlayerCharacter.AttemptToAssignCrewNewJob(module, crew, assign)` already reaches
    the host (test: the guest's call moved a crew member from the greenhouse to the clone lab on the host).
  - Storage and deposit terminals take an item out (`RemoveOneItemFromStorage`, `ReserveDepositItem` /
    `RemoveDepositItem`): not relayed yet (the item then appears in the world, needs more than a call).
  - Genesis terminal (`GenesisInitiatedByPlayer`, end of a planet run), ship assault (`UpdateCurrentShipTarget`):
    not looked at.
- Tests (two windows): all eight guest hooks set. Refinery: the guest's own call without its terminal sent nothing;
  the message to the host set the host's preferred element (-1 -> 5).
- The guest sees no crew assigned to any station (`WorkstationComponent.AssignedCrew` empty on the guest, 1 on the
  host): its crew assignment terminal lists nobody. Not fixed.
- Not checked: workshop and security gate (not in the test ship), real clicks in those terminals.

## 2026-12-22: crew jobs on the guest, storage and deposit dumps (v116)

- Crew jobs: the crew assignment terminal reads the station's `WorkstationComponent.AssignedCrew` and each crew
  member's `WorkModule`; both were empty on the guest.
  - Crew members have no shared id there: no name, `CloneID` 0. Positions agree within about 200 units.
  - v116 (`crewjob.lua`): the host sends `cjob|x,y,station key;...` when a job changes and every 20 s (the guest may
    not have every crew member yet). The guest takes the nearest crew member to each position, sets its
    `WorkModule`, and refills each station's `AssignedCrew` (writing elements of an object array worked).
  - `FindAllOf("BP_BUILDER_CLASS_C")` found nothing: exact class names only. Stations are reached through
    `WorkstationComponent_C:GetOwner()`.
  - Tests: the first message reached a guest with 1 crew member of 4; the next one, 20 s later, set all four (same
    counts per station as the host). The guest moved the greenhouse crew member to the clone lab (the game's own
    call, already relayed by the engine): the host sent the change, the guest showed greenhouse 0, clone lab 1.
  - A first comparison stripped the station keys (they look like positions) and missed changes. Fixed, and covered
    by the self-check.
- Storage and deposit terminals only dump items (sound `Dump...`): `GameState.RemoveOneItemFromStorage(id)`, or the
  deposit's `ReserveDepositItem` then `RemoveDepositItem`.
  - v116 hooks the terminal widgets' own functions (`StorageTerminal.RemoveStorageItem`,
    `DepositTerminal.RemoveDepositItem`; only the guest's screen calls them, and only when an item was removed).
    The host makes the same calls (`prod|dump|0,0,0|id`, `prod|dumpd|deposit key|id`).
  - Tests: storage element 1 went from 3 to 2 on the host.
  - Deposit: the hangar save's deposit holds 4 crates of element 1 but says 8 of 8 free, so the game refuses. With
    the free count set to 4 (test only), the relayed dump succeeded; the crates went from 4 to 2, through the game's
    own two calls in the terminal's order. Not looked into.
- Not checked: real clicks in those terminals.

## 2026-12-22: Genesis and ship assault terminals (v117)

- Genesis terminal (`GenesisTerminal`):
  - Its confirm button calls `PlantExpeditionGameMode.GenesisInitiatedByPlayer()`, and it is enabled only when
    `GameMode.GenesisBossBug.IsDead` (`CheckIfGenesisIsPossible`). Both go through `GetGameMode`, so they fail on a
    client.
  - Bigger problem: with a guest connected, away.lua keeps planets in the ship map, so the expedition game mode never
    runs. The whole Genesis mission lives in it: `IsGenesisBattle`, `SpawnBossBug`, `SpawnAlienEggs`, turrets, fake
    crew, celebration, `Harvester.OnGenesisExpeditionBegin`. So the Genesis mission cannot happen in co-op today,
    even for the host.
  - The shuttle checks `HangarBuilder.IsGenesisPossibleAtCurrentTarget` (galaxy `CheckIfGenesisIsPossible` at the
    ship's position).
  - Plan (roadmap): for a Genesis expedition let the game's own trip run (travel.lua from v89/v90 brought the guest
    along by ClientTravel), then relay the guest's terminal. Needs a save next to a Genesis candidate planet.
- Ship assault terminal: `UpdateCurrentShipTarget` only reads. The action is holding the release button:
  `BP_RescueTankClass.ReleaseRescuedClone()` on the selected tank.
  - v117 relays it (`prod.lua`, kind `rescue`, only while the guest's ship assault terminal is in use).
  - Not checked: no ship assault module in the test ship. The guest's own call also runs locally and may spawn a
    local copy of the clone.
- Load test: v117 loads on both sides, all hooks set.
- `crewjob` on the guest still saw 1 crew member of 4 at the second message (40 s after the join), where an earlier
  run had all four by then: later messages (every 20 s) catch up.

## 2026-12-22: old roadmap items and the startup crash

- Two Phase 3 items were done long ago and are now ticked:
  - Exact instance names: v66 keeps the counter in step, v93 loads with `CreateInstance` and v100 lines the counter
    up with hidden throwaway loads.
  - Why the guest is kicked: `debughooks.txt` logs what the guest reports (`ServerUpdateLevelVisibility`); the server
    drops a client that shows a level the host does not have (v66, v100).
- Startup crash (Phase 3e: 2 of ~8 launches in October, "Unhandled exception" at 0 s):
  - Crash reports on record: 15 at 0 s, all in `Saved\Crashes` on 25-26 Oct. The last one is 26 Oct 15:13, just
    before the move to the UE4SS experimental build (26 Oct, Phase 4i/4j). None in `Saved_CoopHost` or
    `Saved_CoopGuest` since: their 36 reports are all crashes during play (58 to 740 s), from development.
  - Test (scratchpad script, suffix `CrashTest`, 30 s per launch, crash reports counted):
    - 8 launches with `dwmapi.dll` renamed (no UE4SS): no crash;
    - 8 launches with UE4SS and the mod (v117 logged in each window): no crash.
  - Conclusion: the startup crash went away with UE4SS 3.0.1; the current build does not show it.

## 2026-12-22: the game's player init, the pilot stuck in the shuttle (v118)

- The game's own player init for the guest: not used, by choice.
  - `OnLevelLoadedInitializePlayer` (ubergraph 45634): CreatePlayerHud, `InitializePlayer`, then by game mode:
    IsShipBoarding (InitAfterLanding, TeleportPlayerToRandomStartPosition, InitializePlayerAfterPromotion, HUD fade,
    beaming), ship (PromotionNewCaptain unless returning, HUD reset and fade), planet (`PlantExpeditionGameMode` cast).
  - `InitializePlayer`: starting equipment (`AddEquipmentToInventory` 0/0, 1/5, 2/6, 4/3, 5/4), hit post-process,
    `IsPlayerInitialized`; off the ship game mode only, JumpZVelocity 600 and GravityScale 1.8.
  - On the host for the guest's pawn all of that targets player 0 (HUD, sounds, promotion, teleport) and reads the
    game mode. What is useful is already done by the mod (weapons.lua, initfix.lua). Item closed.
- Pilot stuck in the landed shuttle (v108): cause found in `BTT_FindRessource`. When `FindBestResource` finds nothing,
  it calls `SetIsHarvesterFull()` (flag, stand-by, state 2): the pilot goes back to the shuttle for good. In away mode
  "nothing" happens with an early search or rocks put on `ResourceTargetsToIgnore` before the far planet's navmesh is
  built.
- v118 (`pilot.lua`): every 5 s, a pilot marked full while the shuttle's cargo is not full and rocks are left gets its
  flag cleared and `SetIsOnStandBy(false)` (state 0); its ignore list is emptied if it covers every rock left.
- Test (two windows, hangar save, host down alone with `launch.lua`): pilot forced full by script -> "marked full with
  6 rocks left (0 ignored) -> harvesting again" within 3 s, walks off; all 6 rocks on its ignore list and forced full
  -> "(6 ignored) -> harvesting again", then harvested element 10 into the ship shuttle. Way back fine, crew member back
  alive, guest still connected.

## 2026-12-22: pending checks: deposit, rescued clone, crew jobs (v119)

- Deposit dump "4 crates to 2" (v116): not a relay bug. Replayed on the host directly (Reserve then Remove, free count
  set to 4 for the test): element 1 went 4 -> 3, one crate slot freed. Then, with no order at all, the deposit kept
  dropping (3 -> 2, later 1 -> 0, one slot freed each time): the game itself takes crates out of the deposit
  (the refinery's dumper, `BP_RelatedDepositRefineryDumper`, is in the test ship). A relayed order from the guest
  took exactly one (2 -> 1).
- Rescued clone release (v117), tested without a ship assault module: a `BP_RescueTankClass` spawned by script,
  tank 0 filled in the game instance (`RescueTanksData[1].CloneID = 2`), `InitializeRescueTank(0)`, then release.
  - Guest, v118: the tank's opening ends in `SpawnRescuedClone`, which reads the guest's own game instance: a ghost
    clone came out on the guest only (0 -> 1 crew near the tank).
  - v119 (`prod.lua`): the guest's hook on `ReleaseRescuedClone` empties its own tank of that number at once
    (`SetRescueTankEmpty`). Same test: "guest's own rescue tank 0 emptied", no crew came out.
  - Host, through the relay's own code (`order_for_guest` with `prod|rescue|<tank key>|`): the clone came out
    (crew 4 -> 5), tank emptied; the guest sees 5 crew too (replicated).
  - Left: the guest's tanks show its own save's occupants, not the host's (InitializeRescueTank reads the local game
    instance). Copying them needs the crew names (Text: never written from Lua); not done.
- Crew jobs catch-up (v116): the guest had 1 of 4 crew at the first two messages (20 s, 40 s) and all 4 assigned at
  the third (60 s). The released clone was then counted with no job, as in the game.

## 2026-12-22: rescue tanks' contents on the guest (v120)

- The tanks and the ship assault terminal read `Genesis_GameInstance.RescueTanksData` (4 `CrewSaveData`): the tank
  shows the body from CloneID and IsFemale; the terminal shows Name, CloneID, CloneTier, Experience. On the guest
  that array is its own save's.
- v120 (`tanks.lua`): the host sends `rtk|clone,female,tier,xp,ability,name;...` (4 entries, clone -1 = empty) when it
  changes and every 30 s; the guest writes the fields one by one, the name with `e.Name = FText(name)`, then calls
  `InitializeRescueTank(index)` on the tanks whose entry changed. A tank with `IsReleasing` is skipped (its opening
  ends in SpawnRescuedClone, which must find it empty, v119). Self-check `tools/test_tanks.py`.
- Writing a Text field with an `FText(...)` object worked on the guest and on the host (read back, no freeze): the
  v110 freeze came from another way of writing `CurrentName`.
- Test (two windows, tanks spawned by script): guest tank 1 empty and hidden; host fills its tank 1 (clone 3, female,
  tier 2, XP 150, "Lena Voss") -> sent at once, guest's entry identical, its tank shows the body. Then the guest
  releases its tank 1 and the host releases its own through `order_for_guest`: crew 4 -> 5 on both sides (no ghost),
  both entries empty after.
- Not checked: a real ship assault module and a clone rescued on a boarding.
