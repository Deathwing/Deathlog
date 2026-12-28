# Deathlog

See where Hardcore players died, what killed them and which creatures account for the most deaths in a zone. Open `/dl` to search the log or check a route before you leave town. Deathlog supports **Classic Era, TBC Anniversary and WoW Forever**.

![Deathlog window with the searchable death log](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/deathlog_deathlog.png)

## Quick start

1. Open `/dl` and use the info button to check your character's tracking status. On TBC it also explains how to enable Soul of Iron.
2. Search by character, class, level, race, guild, zone or cause of death. Narrow results by realm or level range.
3. Pick a zone to see death locations and its deadliest creatures. Turn on the world map heatmap to spot dangerous stretches of your route.
4. Type `/dl minilog` or Ctrl-click the minimap button to keep a small log visible while you play.

## Installation

The [CurseForge download](https://www.curseforge.com/wow/addons/deathlog) includes everything in one folder. [Wago](https://addons.wago.io/addons/deathlog) and [WoWInterface](https://www.wowinterface.com/downloads/info27170-Deathlog.html) include the companion folders. [Deathlog Data](https://www.curseforge.com/wow/addons/deathlog-data) provides separate statistics updates.

For a manual install, choose one option from [GitHub Releases](https://github.com/Deathwing/Deathlog/releases).

- **One folder** — `Deathlog_Embedded.zip`.
- **Separate folders in one download** — `Deathlog_Bundled.zip`.
- **Separate downloads** — for the full set, install `Deathlog.zip`, `DeathlogData.zip`, `DeathNotificationLib.zip`, `DeathNotificationLibData.zip`, `ProfanityLib.zip` and `ProfanityLibData.zip`.

Extract every folder into your client's `Interface/AddOns` directory and restart the game.

## Supported clients and languages

- **Classic Era** tracks deaths on official Hardcore realms.
- **TBC Anniversary** uses Soul of Iron. If a nearby player loses the buff, Deathlog can prompt you to report the death even when that player has no addon.
- **WoW Forever** uses your own log for statistics and heatmaps until enough Forever deaths have been collected for shared statistics.

Your personal log keeps your own deaths across characters, including deaths on normal characters. Hardcore deaths also appear in the shared log. Deathlog works alongside Hardcore, HardcoreTBC and UltraHardcore. You can run it on its own. It does not verify solo self-found runs.

Deathlog reads Blizzard death messages in the supported client languages. The interface follows your game language where translated and falls back to English. Some details depend on what the game or the reporting player shares.

## Features

### Alerts and the minilog

Choose from six alert themes, with portraits or animated creature models. In `/dl options`, adjust the minilog font and columns. You can include playtime and the name of the player who relayed a report.

![Death alert with a creature portrait](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/deathalert.png)

![Custom minilog showing recent deaths](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/deathlog_custom.png)

Customize alerts with `<name>`, `<race>`, `<class>`, `<level>`, `<guild>`, `<source>`, `<zone>`, `<playtime>`, `<last_words>` and `<reported_by>`. Parentheses show a group if at least one value is present. Square brackets require every value in the group. Try this format in the alert editor, which checks tags and brackets as you type.

`<name>( the <race> <class>)[ of <guild>] has been slain by <source>[ at lvl <level>][ in <zone>].`

### Maps, instances and creatures

Compare deaths by class and level in a zone or across Kalimdor, the Eastern Kingdoms and Outland. Browse Classic and TBC dungeons and raids in the instance list. Creature pages show locations, models and rankings by total or normalized kills.

![Westfall death locations and statistics](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/statistics_westfall.png)

![Instance statistics for dungeons and raids](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/instance_stats.png)

![Creature kill rankings and models](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/creature_stats.png)

The skull icon turns red in dangerous areas. Hover a creature to see its ranking in the tooltip. These rankings reflect recorded deaths. A quiet area on the map can also mean few players have reported there.

![Heatmap warning icon](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/heatmap_icon.png)

![Creature death ranking in the tooltip](https://raw.githubusercontent.com/Deathwing/Deathlog/master/git_images/tooltip_mod.png)

### Reports, privacy and moderation

- Deathlog can record party and raid deaths, fill in missing character details with a background `/who` lookup and exchange records with nearby Deathlog users. In **Database Sync**, choose how your log synchronizes. Playtime sharing has a separate opt-out.
- **Reported by** identifies the sender of a relayed death. Right-click a report to report a player to Blizzard or ignore future broadcasts from a sender. Deathlog filters suspicious reports, but player reports can still be wrong.
- **Hide name** removes that character's entries from your local view and stops your client sharing them. Other players keep their copies. Use `/dl hidden` to review hidden names.
- The main menu shows your entry count and contact details for contributing records. Players with large logs may see a one-time invitation to contribute.

## Commands

- `/dl` or `/deathlog` opens the main window. `/dl options` opens settings.
- `/dl minilog` toggles the small log. `/dl alert` previews a death alert.
- `/dl sync` shows synchronization status. `/dl recompute` recalculates local statistics.
- `/dl hidden` lists hidden names. `/dl unhide <name>` removes one from the list.
- `/dl versions` shows installed versions. `/dl update` shows download links and `/dl changelog` opens release notes.

## Help and feedback

Join [Discord](https://discord.gg/TrJFGcah7z) for help or suggestions. Include your client and the output of `/dl versions` when reporting a problem.

The community collection includes over one million death records. Browse the [statistics wiki](https://github.com/Deathwing/Deathlog/wiki) or use the [Classic Era database](https://github.com/Deathwing/Deathlog/blob/master/database/db_vanilla.json) and [TBC database](https://github.com/Deathwing/Deathlog/blob/master/database/db_tbc.json) for your own projects.

[Changelog](https://github.com/Deathwing/Deathlog/blob/master/CHANGELOG.md) · [Source code](https://github.com/Deathwing/Deathlog) · [Deathlog Data](https://www.curseforge.com/wow/addons/deathlog-data)

## Related addons

[Deathmap Live Tracker](https://www.curseforge.com/wow/addons/deathmap-live-tracker) connects eligible Hardcore characters to [Deathmap](https://wowdeathmap.com/) through the [Companion app](https://wowdeathmap.com/companion). [Achievements](https://www.curseforge.com/wow/addons/achievements-addon) tracks your character's goals and statistics.

## Credits and license

**Yazpad** (aaronma37) created [the original Deathlog](https://github.com/aaronma37/Deathlog) and maintained it from 2023 until early 2025. **Deathwing** maintains this fork under the [GNU GPL v3](https://github.com/Deathwing/Deathlog/blob/master/LICENSE).

- Copyright 2023–2025 Yazpad (Aaron Ma), original author
- Copyright 2023–2026 Deathwing, current author
