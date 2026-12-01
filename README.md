# PixelForce - OoTMM Tracker

A comprehensive tracker for the **Ocarina of Time / Majora's Mask** ([OoTMM](https://github.com/OoTMM/OoTMM)) randomizer. Built with [Godot Engine](https://godotengine.org/), this tool helps players track locations, items, and progression during their randomizer playthroughs.

> [!IMPORTANT]
> This tracker is developed and tested against **build-dev** releases of the [OoTMM](https://github.com/OoTMM/OoTMM) randomizer — **not** stable tags (e.g. `v32`, `v33`). Location names, item lists, spoiler-log format and logic rules differ between build-dev and stable builds, so this tracker may misparse logs or misjudge reachability if your randomizer is not a matching build-dev version.

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/7d7b5bb9-8c42-45fb-b1e3-b581864d4f3e" />

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/b928148b-09ab-4fa6-b71c-68fdc2cb618e" />

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/9ac11891-c92f-4837-8911-2d08f1fada9c" />

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/711a8f63-7ef1-4bd3-970f-cb912dba44b4" />

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/aeb833be-06b1-438d-a6d4-78c5ccd840cf" />

<img width="1538" height="928" alt="image" src="https://github.com/user-attachments/assets/80db5fa8-9c29-4fc4-90bd-d019bc5fbaac" />


## Features

- 📍 **5400+ locations** tracked across both OoT and MM worlds
- 🗺️ **Interactive map** with region markers, entrance markers, and quick-jump navigation
- 🎒 **Item tracker** with progressive counters for equipment, bottles, songs, masks, keys, and tokens
- ⚙️ **Settings panel** mirroring OoTMM randomizer options (JP layouts, MQ dungeons, song events, souls, rusty keys, clocks, shop prices and more)
- 🤖 **AutoTracker** support via WebSocket and TCP memory reading
- 💾 **Save/Load** progress and spoiler log parsing (settings, entrances, song events, special conditions)
- 🌍 **Multi-world** support with per-world reachability caches
- 🔍 **Advanced filters** (by world, game, checked status, reachability)
- ⏳ **Age & time-aware logic** — child/adult reachability, OoT day/night, MM three-day cycle, time-travel age blur
- 🧭 **GPS route planner** — logic-aware pathfinding between any two locations, with shuffle-aware entrance markers and JP-layout filtering

## Tabs Overview

### 📋 Locations

The main checklist view. Load a spoiler log (`OoTMM-Spoiler-*.txt`) to populate all locations with their randomized items.

- **Tree view** — locations grouped by region and sub-region
- **Checkboxes** — mark locations as visited; counters update automatically `[checked/available/total]`
- **Filters** — filter by World, Game (OoT/MM/Both), Checked status, Reachability (logic-based)
- **Search** — quick text search across all location names
- **Status bar** — shows total locations, checked count, and current mode (single/multi-world)
- **Color coding** — green for checked, red for unreachable, blue for available

### 🗺️ Map

Visual map of all regions from both games with interactive markers.

- **Region tree** — navigate to any region (Kokiri Forest, Clock Town, Water Temple, etc.)
- **Map images** — high-quality room/region maps loaded from `region_maps.json`
- **Markers** — location markers (chests, NPCs, etc.) with reachable-count digits
- **Entrance markers** — shuffle-aware portals/doors with "Leads to / Comes from" navigation
- **Quick Jump** — instant navigation to spawns, warp songs, owl statues, wallmasters (MQ-aware) and telescopes
- **JP & MQ awareness** — markers and subregions follow JP-layout and Master Quest settings
- **Zoom & Pan** — mouse wheel to zoom, drag to pan
- **Filters** — show/hide by status (unchecked, available, unreachable) and logic reachability
- **Counters** — each region shows `[collected/available/total]`

### 🎒 Items

Visual item tracker with progressive counters for all collectibles.

- **Equipment** — swords, shields, tunics, boots, tools (bow, hookshot, bombs, etc.)
- **Health & Magic** — heart containers, heart pieces, magic meter upgrades
- **Bottles** — track bottle contents (milk, fairies, bugs, fish, etc.)
- **Songs** — OoT and MM songs with progressive counters (notes mode supported)
- **Masks** — all transformation and regular masks
- **Keys** — dungeon keys, boss keys, silver rupees, skull tokens, stray fairies, rusty keys
- **Upgrades** — wallets, scales, strength, ammo upgrades
- **Color-coded panels** — each category has its own visual panel

### ⚙️ Settings

Configure randomizer settings to match your seed. Settings affect logic evaluation and item availability.

- **Categories** — Main, Shuffle, Events, Cross, Misc, Progressive, Extensions, Shared, Ageless, Age Requirements, World, Special Conditions, Tricks, Glitches, Shop Prices, Locations, Prices
- **Widgets** — checkboxes for boolean options, spinboxes for numeric values, enums for multi-choice
- **Examples** — Bombchu Behavior, Din's Fire in MM, Farore's Wind in MM, progressive wallets, etc.

### 🤖 AutoTracker

Automatically track game state by connecting to an emulator or randomizer daemon. The WebSocket daemon and multiplayer client are provided by the [OoTMM multiplayer](https://github.com/OoTMM/multiplayer) project.

- **WebSocket** — connect to OoTMM daemon (default: `127.0.0.1:39278`)
- **TCP Memory Reader** — read game memory directly from emulator (port `13249`)
- **Event log** — real-time log of connection status and game events
- **Map switching** — automatically switches map region based on player location

### 🧭 GPS

Logic-aware route planner between any two locations. Select **From** and **To** points, pick a world, and the GPS tab will compute the shortest path that respects your current items, settings, and entrance shuffle.

- **From / To selectors** — grouped by game (OoT / MM) and region, with JP-layout filtering (e.g. `JP Climb Grotto` only appears when `Deku Palace` JP-layout is enabled)
- **World filter** — per-world routing for multi-world seeds
- **Logic-aware edges** — every step is checked against `LogicEvaluator`: marker rules, walk conditions (DNF-expanded), quick-jump requirements, age context, and time-of-day
- **Shuffle-aware** — entrance markers follow the current shuffle mapping; a marker like `Market → Mask Shop` can route into MM when its code is shuffled to `MM_CLOCK_TOWN_FROM_CLOCK_TOWER`
- **Obeying access logic** — if a direct walk is blocked (e.g. no longshot across Lost Woods bridge), the planner finds a legal detour (e.g. via Kokiri Forest)
- **Internal macro collapsing** — intermediate `div`-macros that aren't in `gps.json` are used for graph connectivity but hidden from the output; only "known" map names are printed
- **Duplicate-line suppression** — consecutive walk steps inside the same map are collapsed into a single line
- **Cost by visible lines** — shortest-path is measured by the number of output lines, not raw graph hops, so the displayed route is genuinely the shortest one you'll read
- **Live updates** — polling + signal subscriptions react to item pickups, setting changes, shuffle reloads and spoiler-log loads without manual refresh
- **Output format** — marker rows show `entrance_code - Map Name`, walk rows show `- Map Name`, quick-jump rows show `QJ name - Map Name`

## Troubleshooting & Known Limitations

### ⚠️ Performance & Minor Lag
- **Initial Load & Filtering**: The tracker processes over 5,400 locations and evaluates complex logic graphs in real-time. You may experience brief freezes when loading a large spoiler log, switching map regions, or applying advanced filters (e.g., "Reachable"). Reachability is computed asynchronously, so short stale states are expected and depend on your system's CPU.
- **Rapid UI Updates**: Checking/unchecking locations in rapid succession might cause slight UI delays as counters and logic states recalculate across the entire graph.

### 🔌 AutoTracker Disconnects
- **Emulator State**: The TCP memory reader (default port `13249`) requires the emulator to be actively running. Pausing, closing, or crashing the emulator will immediately break the connection.
- **Daemon & Firewall**: The WebSocket connection (default port `39278`) relies on the OoTMM randomizer daemon. Ensure the daemon is running and that your firewall/antivirus is not blocking local loopback connections (`127.0.0.1`).
- **Memory Address Shifts**: Major updates to the emulator or the randomizer may change memory addresses, temporarily breaking the TCP reader until the tracker is updated.

### 🧠 Logic Inaccuracies
- **Version Mismatch**: The tracker's logic rules (`data/logic/**/*.json`, `logic_macros.gd`, `logic_evaluator.gd`) are synced to the current **build-dev** branch of OoTMM, not to stable releases (`v32`, `v33`, ...). Stable builds use different logic/data, so "Reachable"/"Unreachable" states and spoiler-log parsing can be inaccurate unless you're running a matching build-dev version.
- **Edge Cases**: Highly specific interactions involving multi-world item dependencies or obscure glitch combinations might not be perfectly mirrored in the tracker's logic evaluator.

### 🧭 GPS Route Planner
- **Incomplete regions**: GPS can only route through regions that are registered in `data/gps.json`. If a region (e.g. Woodfall, Snowhead) is not yet added, paths that must cross it will report "No route available yet" even when logically reachable.
- **Marker coverage**: Entrance markers are matched by their `marker_name` side (e.g. `Market (Gate Side)`) against `gps.json` places. If a side name has no matching place, the marker is skipped and its door is not part of the graph.
- **Shuffle edge cases**: The planner uses the current shuffle mapping. If a shuffled destination code has no consumer macro in the logic closure, the marker is skipped — re-load the spoiler log after changing shuffle to refresh.

### 📄 Spoiler Log Parsing
- Ensure your spoiler log is generated by a standard, compatible version of the OoTMM randomizer. Heavily modified or outdated spoiler log formats may fail to parse correctly, resulting in missing locations or items.

## Installation

### From Release

1. Download the latest release from the [Releases](https://github.com/Memych/PixelForce/releases) page
2. Extract the archive
3. Run `PixelForce_OoTMMTracker.exe`

### From Source

**Requirements:**
- [Godot 4.x](https://godotengine.org/download)

**Steps:**
1. Clone the repository:
   ```bash
   git clone https://github.com/Memych/PixelForce.git
   cd PixelForce
2. Open project.godot in Godot 4.x (Project Manager → Import)
3. Press F5 to run, or use an export preset to build PixelForce_OoTMMTracker.exe

## Credits

- OoTMM Randomizer — [OoTMM/OoTMM](https://github.com/OoTMM/OoTMM?spm=a2ty_o01.29997173.0.0.6d80c92125ZyHA)
- OoTMM Multiplayer Client (AutoTracker daemon) — [OoTMM/multiplayer](https://github.com/OoTMM/multiplayer?spm=a2ty_o01.29997173.0.0.6d80c92125ZyHA)
- Godot Engine — [godotengine.org](https://godotengine.org/?spm=a2ty_o01.29997173.0.0.6d80c92125ZyHA)
- Fonts — MegaMan10Regular, FOT-ChiaroStd-B
