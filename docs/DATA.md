# Data sources

The addon's `Data/*.lua` files are generated. They are built on the player's PC from other addons installed in the game, from public game databases, and from the players' own auction scans. **None of the third-party data is redistributed in this repository.** Each generated file is replaced by a short stub that names its source.

| Data file (ForeverSquire) | Source | Builder | License of the source (as found in the source) |
|---|---|---|---|
| `QuestieData.lua` | QuestieDB (WoW: Forever build) | `squire/build_data.py` → `forever/squire_sources.py` | GPL-3.0 with additional licensing notes |
| `RecipeData.lua`, `GearWeights.lua` | OneForAll | same | GPL-3.0-or-later |
| `TaxiData.lua` | Shortest Path Forever | same | GPL-3.0-or-later |
| `TrainingData.lua` | What's Training | same | MIT |
| `GatherData.lua` | GatherMate2_Data | same | no license file |
| `DungeonData.lua` | ForeverDungeonJournal | same | no license file |
| `ItemList.lua`, `GuideData.lua`, `FarmData.lua`, `NoDisenchant.lua` | VMaNGOS world database, pfQuest | `build_itemdata.py`, `build_guidedata.py`, `build_farmdata.py`, `build_nodisenchant.py` | see those projects |
| `ClassRewards.lua`, `QuestFixes.lua` | outof.games' WoW: Forever database | `squire/class_rewards.py`, `squire/quest_fixes.py` | a website |
| `PriceData.lua` | the players' own auction-house scans | `forever/squire_prices.py` | ours; written on each PC, never committed |
| `Journey.lua`, `Plans.lua`, `FromApp.lua`, `Import.lua` | the desktop app, from the player's saved file | `forever/squire_journey.py`, `squire_plans.py`, `squire_link.py` | per-player; ship as empty placeholders |

The retired v2 addon (`AddOns/ArthasForever2/Data`) used the same sources through the `build_*.py` scripts at the repository root.

## Rebuilding

With the source addons installed in the game, run:

```
python squire/build_data.py
```

It reads each source addon, builds the data file, and stamps it with the source version. The desktop app does the same on its own whenever an installed source addon is newer than its stamp.

## Tests and the data

Many tests load the real data files, so in this published copy, where each file is only a stub, they fail. That's expected: the repository is for reading, not running.
