# Deathlog Data

Add zone, creature and class statistics to [Deathlog](https://www.curseforge.com/wow/addons/deathlog). The statistics draw on more than one million recorded deaths, so you can explore dangerous areas before your own log fills up.

## Quick start

If you installed Deathlog from CurseForge, Wago or WoWInterface, you already have this data. Use the separate package for independent statistics updates or a split GitHub install. Open `/dl` in the main addon to browse the results.

## Installation

1. Install [Deathlog](https://www.curseforge.com/wow/addons/deathlog) with its libraries. For manual installation, [GitHub Releases](https://github.com/Deathwing/Deathlog/releases) offers `Deathlog_Bundled.zip` with all six folders or `Deathlog_Embedded.zip` with everything in one folder.
2. For a separate data update, install [Deathlog Data](https://www.curseforge.com/wow/addons/deathlog-data) or extract `DeathlogData.zip` beside `Deathlog` in `Interface/AddOns`.
3. Restart the game and use `/dl versions` to check the installed copies. The newer data copy wins.

`DeathlogData.zip` contains statistics only. The main addon provides the window, alerts, commands and minimap button. See the [split installation instructions](https://github.com/Deathwing/Deathlog#installation) for the full list of downloads.

## Supported clients and languages

- **Classic Era Hardcore** and **TBC Anniversary Soul of Iron** have separate collections. Each client loads its own statistics.
- **WoW Forever** computes statistics from your own log until enough Forever reports are available for a shared collection.

The main addon handles translations. Some labels fall back to English. Rankings reflect recorded deaths, and coverage varies by place and creature.

## Help and feedback

Share corrections on [Discord](https://discord.gg/TrJFGcah7z). Include the client, zone or creature and the output of `/dl versions`.

[Deathlog guide](https://github.com/Deathwing/Deathlog#readme) · [Data changelog](https://github.com/Deathwing/Deathlog/blob/master/Data/CHANGELOG.md) · [Statistics wiki](https://github.com/Deathwing/Deathlog/wiki) · [Source code](https://github.com/Deathwing/Deathlog)
