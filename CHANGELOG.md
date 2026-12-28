# Changelog

## Unreleased

- Voice: push-to-talk works again. `bs_voice` blocked the talk control on every frame, so the voice layer never transmitted. It is now blocked only while no talk key is held (or the player is muted). See `docs/RADIO.en.md`.
- Radio: the three radio items have their own direct range (field 300 m, expedition 700 m, military 1500 m; a pair uses the shorter one). On direct links the sound gets worse with distance, with static and dropouts near the edge. Values are tunable in `bs_radio/shared/walkie.lua` and `bs_voice/client.lua`.

## BS19 v1.2.1

A small hotfix on top of v1.2.0. No database changes and no new or removed resources.

- Dropdown lists are readable again. Opening a list such as the Safe Zone field in the admin trader editor showed pale text on a white background. Lists now use a dark background, light text and a clear highlight on the selected option, in the admin menu, trader editor, F1 config, atlas, building, squad menu and every menu that uses the theme. Thanks to Knox for the report.
- Workshop category tabs keep their contrast over bright ground, so they stay readable in daylight.
- Long actions in the survivor and dog wheel (F5) wrap onto two lines instead of being cut off.

### Updating from v1.2.0

Replace the eight files listed in update-v1.2.1.json (bs_admin, bs_atlas, bs_building, bs_config, bs_factions, bs_radial, bs_traders, bs_ui), or replace those resource folders. Restart the server. Fresh installs from the txAdmin recipe already include the fix.

## BS19 v1.2.0

- Carter designed a new inventory layout. Switch between Carter's Inventory and Legacy in Settings without moving any items. The game remembers your choice.
- Open character selection from the pause menu. The server checks whether it is safe to leave your current survivor.
- Use E for a nearby action or open the targeting wheel when several options are available. Server owners can choose the interaction mode.
- Building has a searchable catalogue, previews and snap markers. Large categories now have pages. The new building pieces use the Kenney Building Kit, contributed by sibaaa2k17-boop.
- Put a companion away and call them back later without dismissing them. Server owners can also enable stray dogs.
- Walkers react to melee hits. Players can shove, stomp and finish a takedown.
- Fishing adds line tension. Vehicle repairs include temporary fixes and workshop options.
- Convoys can follow a clock schedule or an interval. Server owners choose whether to enable them.

- The txAdmin recipe downloads and enables The Apocalypse Project in smaller parts. Existing servers can keep their map.
- Melee hits can interrupt bites. Blunt weapons can stagger walkers, and blades can cause bleeding.
- Parkour changes cover vaults, ledge grabs, climbing, landing rolls and perk progression.
- Inspect vehicle damage, tow a car or refuel with a jerrycan. Server owners can enable vehicle upgrades, claimable buildings and hand-loaded magazines.
- Weapon handling includes condition, jams and magazine checks. Weapon stickers have been removed.
- Fixes cover excessive walker knockback, weapon carryover between survivors, crowded building menus and overflowing vest and backpack grids.

### Upgrading from v1.1.0

Read How to update.txt before upgrading an existing server. Back up files and database together. The resource file list in update-v1.2.0.json compares against the v1.1.0 tag. This release adds bs_building_assets and bs_k9 and retires bs_bodycam and bs_fighting. Remove their old startup lines.

### Known issues and checks before opening your server

- Wooden doors could leave the preview stuck on Checking. The snap and cancel changes still need live confirmation on existing bases.
- Check wall grabs and landing rolls on the ledges your players use.
- Check the survivor framing in Carter's Inventory with your clothing packs. Players can switch back to Legacy in Settings.
- Test the database upgrade on a backup first. Fresh txAdmin installation and existing-server upgrades still need end-to-end verification.

## BS19 v1.1.0

The first big content update since the beta. It adds parkour, a new fighting system, Survivor Link companions, a Dark Zone, proximity voice with radios, a weapon customizer and a lot of fixes. Several of these systems are new and only lightly tested, so read the known issues below before you put it on a live server.

### New

- Parkour: vaults, climbs, wall kicks, ledge hangs, landing rolls and the Mouse 4 slide. Built on the game's own climb with a stuck-move guard (`/parkourreset`).
- Fighting: freeflow melee against zombies and players. Tap LMB for light hits, hold it for heavy hits and finishers, RMB to lock on, plus Q and R. Each weapon has its own hits-to-kill (blades 1, blunt 3-4, fists 6).
- Fighting and parkour test menu for admins (bs_fpdebug).
- Survivor Link: an NPC companion who follows or holds position, trades with you, joins your squad frames and can be revived. Has its own admin tab in F10.
- Dark Zone: a rotating PvP area with contaminated loot, extraction points and its own ranks and gear. Off by default (F1 > Dark Zone).
- Proximity voice and radios (bs_voice, bs_radio): walkie-talkies, batteries, relay coverage and radio power. bs_voice replaces pma-voice.
- Relay sabotage and restoration contracts (bs_missions).
- Wasteland Pass: a free 100-tier season pass with challenges.
- Survivor condition and character record (bs_survivor).
- Bodycam camera mode: a chest-mounted view with lens overlay, switchable in ESC settings and F1.
- Customize Weapon: a workbench with a front camera, drag-to-mount attachments, RGB paint per part, stickers, undo/redo and dark backdrops. The O menu mounts attachments in the field.
- Original weapon attachment models (three sets, loaded automatically with bs_weapons).
- Hybrid zombie population: cheap local walkers fill the streets and become full networked zombies when they notice you. Busier towns, hot zones, fewer walkers at night. F1 switch, on by default.
- Building v2: power, generators, faction flags and new pieces.
- Faction emblems: build your own emblem or pick a preset; banners and flags use it in the world.
- UI themes, new fonts, a clothing wheel in the F5 menu and a vMenu-style F10 noclip (with an optional backslash key).
- Ground loot, scavenging and the inventory vicinity strip with drag-to-ground and pickups.
- Fishing and outdoor jobs, more firearms, attachments and armorer stock, and painted icons for every item and attachment.
- First compatibility layer for ESX and Qbox scripts (bs_esx_bridge, qbx_core). Shipped but not started; see server.cfg.

### Improved

- Character selector loads faster, with new scenes (Grapeseed by default) and cleaner camera handoff on spawn.
- First-person view no longer clips through the body.
- Zombie hit effects land on the impact point, with optional damage feedback.
- Squad and faction frames include linked companions.
- HUD detects replacement HUDs, with an F1 override.
- Loading screen and Atlas follow the server language.

### Fixed

- Zombies that could not be killed: death is now confirmed by the server and leftover peds are cleaned up (`/zinspect` for staff).
- Zombies no longer stand on rooftops.
- Interactions no longer target through walls or outline vehicles.
- Faction poles no longer snap onto raised ground.
- Trainer, doctor and service NPCs are no longer removed by ambient cleanup.
- Backpack windows, storage scrolling and equipped backpacks seen by other players.
- Noclip resets properly on exit and places you on the ground.

### Database

Four new migrations (045 Dark Zone, 046 building v2, 047 faction emblems, 048 backpack items). They run on their own the first time bs_core starts. 048 renames the old backpack items and keeps their contents.

### Known issues

- Fighting: some attack clips can still T-pose the character. A guard catches most of them, but not all.
- Parkour: lightly tested. Some moves fail on certain walls and ledges.
- Weapon stickers: orientation and depth can be wrong on some weapons. Off by default (F1 > Weapons).
- Bodycam: framing and the third-person toggle are not fully tested.
- Hybrid zombies: new and untested at full player counts. If you see problems, switch it off in F1 to go back to the old spawner.
- ESX and Qbox bridges are partial. Many scripts will not work yet.
- Survivor Link, Dark Zone, the Wasteland Pass and voice/radio have had little testing with many players.
- Issues from 1.0.0-beta that are still open: convoy routes and power station panels are estimates, boars may not attack, mission kill steps can finish early when the zombie cap blocks spawns, and skinning needs the server to see the animal dead.

Please report anything else on [Discord](https://discord.gg/cMqazwj6c7).


## BS19 v1.05 Hotfix

Fixes for the public release. No v1.1 systems are included.

- Fixed NPC targeting crashes, targeting through walls and progress bars staying on screen.
- Fixed refused inventory moves and unreliable character captures.
- Fixed selector camera/fade races and streaming focus left behind after spawning.
- Chat recovers from lost focus, stale panels and an unresponsive page.
- Fixed unavailable clothing entries and hard-to-reach checkout controls.
- Improved zombie hit/death reporting, takedown checks and recovery after knockdowns.
- Protected service NPCs from cleanup and corrected faction pole placement.
- Fixed interrupted give-up holds and repeated tutorial prompts for established characters.
- Staff teleports wait for collision; texture recovery is available in troubleshooting settings.
- Reduced repeated HUD, interaction and population work.

Read `How to update.txt` before copying files onto an existing server. Edited scripts need a comparison and merge; this update does not replace your database or server configuration.

## BS19 1.0.0-beta

First public release of BS19 (BeyondSurvival), a from-scratch RPG and zombie survival framework for FiveM. It installs with a single txAdmin recipe and runs with its own database tables, so there is nothing to convert from another framework.

### Highlights

- Networked zombies with difficulty scaling.
- Survival needs: hunger, thirst and the rest of the body upkeep.
- Inventory, traders and a working economy.
- Skills, factions and squads.
- Building with locks and vending crates.
- Operations: a power station, control points, and mission chains with an in-game editor.
- Convoys (off by default).
- The Apocalypse Project map is not bundled (https://github.com/Arcainex/The-Apocalypse-Project). It is an optional step in the install guide: download it, put it in resources/[map] and uncomment its ensure line in server.cfg.
- Hunting.
- Vehicles.
- F1 config console with presets (Default, Easy, Hardcore, PvP), so you can tune the server without editing files.
- 9 languages: English, German, Spanish, French, Italian, Polish, Portuguese, Russian and Turkish.
- Install through the txAdmin recipe. See docs/INSTALL.en.md.

### Known issues

This is a beta. Everything new in it is only lightly tested, so expect rough edges.

- Convoy default routes and power station panel positions are estimates. Fix them for your map with /convoyroute and F1 > Operations > Move here.
- Boars may not attack.
- Mission kill steps can complete early if the zombie cap blocks spawns.
- Skinning needs the server to see the animal dead, so a carcass that only the client thinks is dead cannot be skinned.

Please report anything else you find on the issue tracker.
