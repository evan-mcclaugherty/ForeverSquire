#!/usr/bin/env python3
"""DATA-20: QuestieDB, ForeverDungeonJournal and GatherMate2_Data are the source of truth; the addon follows their
updates (the player, 11-24: "QuestieDB and ForeverDungeonJournal, are the source of truth, we align with their updates, their
new updates, their data").

Each built file names what it was built from (its first lines: "-- Source: <addon> <version> (<fingerprint>)"); a
source on disk with another stamp is built again:

  * QuestieDB -> Data/QuestieData.lua, then the farm list's mobs from it again (QUEST-05c, compare_questie.py farm
    --write: only mobs that differ) and the dungeons (build_dungeondata.py reads QuestieData.lua);
  * ForeverDungeonJournal -> Data/DungeonData.lua;
  * GatherMate2_Data -> Data/GatherData.lua (FARM-42n, build_gatherdata.refresh);
  * WhatsTraining -> Data/TrainingData.lua (TRAIN-17: Forever's class trainers' lessons, build_trainingdata.py);
  * ShortestPathForever -> Data/TaxiData.lua (JOURNEY-13: the flight network and class teleports, build_taxidata.py).

The files each build read are kept under sources/ so a build never needs the game's folders. A source that is not on
disk changes nothing. install_addon.py runs this before every install; run it alone with:

    python data_sources.py [AddOns folder]
"""
import shutil
import sys
from pathlib import Path

import build_dungeondata as BD
import build_gatherdata as BG
import build_questiedata as BQ
import build_trainingdata as BT
import build_taxidata as BX

ROOT = Path(__file__).resolve().parent
ADDONS = BG.ADDONS
STAMP = '-- Source: '


def stamp_of(out):
    """The stamp a built file names ("-- Source: X -- ..." in its first lines), or None."""
    out = Path(out)
    if not out.exists():
        return None
    with open(out, encoding='utf-8', errors='replace') as f:
        for n, line in enumerate(f):
            if n >= 12:
                break
            if line.startswith(STAMP):
                return line[len(STAMP):].split(' -- ')[0].strip()
    return None


def keep(files, folder, dest):
    """The files a build read, copied to dest at their places under folder (dest emptied first)."""
    folder, dest = Path(folder), Path(dest)
    if dest.exists():
        shutil.rmtree(dest)
    for f in files:
        to = dest / Path(f).relative_to(folder)
        to.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(f, to)


def questie_farm(folder):
    """QUEST-05c again after a new QuestieDB: the farm list's mobs that differ from its spawns."""
    import compare_questie as CQ
    CQ.farm_write(CQ.farm(folder))


def refresh_all(addons=None, log=print, Q=BQ, D=BD, G=BG, farm=questie_farm, T=BT, X=BX):
    """Rebuild what changed; returns the names rebuilt."""
    addons = Path(addons or ADDONS)
    done = []
    q = addons / 'QuestieDB'
    newQ = False
    if any(q.glob('QuestieDB_*.toc')):
        have, was = Q.source_stamp(q), stamp_of(Q.OUT)
        if have != was:
            log(f'QuestieDB changed: {was or "unknown"} -> {have}; building the quest data again')
            Q.main(['build_questiedata.py', str(q)])
            keep(Q.source_files(q), q, Q.KEPT)
            farm(q)
            done.append('QuestieDB')
            newQ = True
    d = addons / 'ForeverDungeonJournal'
    if (d / 'ForeverDungeonJournal.toc').exists():
        have, was = D.source_stamp(d), stamp_of(D.OUT)
        if have != was or newQ:
            log(f'ForeverDungeonJournal {"changed: " + (was or "unknown") + " -> " + have if have != was else "built again with the new QuestieDB"}')
            code = D.main(['build_dungeondata.py', str(d)])
            if not code:
                keep(D.source_files(d), d, D.KEPT)
                done.append('ForeverDungeonJournal')
    msg = G.refresh(addons, None)
    if msg:
        log(msg)
        done.append('GatherMate2_Data')
    w = T.folder_of(addons)                                                              # TRAIN-17
    if T is not None and (w / 'WhatsTraining.toc').exists():
        have, was = T.source_stamp(w), stamp_of(T.OUT)
        if have and have != was:
            log(f'WhatsTraining changed: {was or "unknown"} -> {have}; building the training data again')
            if not T.build(w):
                keep(T.source_files(w), w, T.KEPT)
                done.append('WhatsTraining')
    if X is not None:                                                                     # JOURNEY-13
        sp = X.folder_of(addons)
        have, was = X.source_stamp(sp), stamp_of(X.OUT)
        if have and have != was:
            log(f'Shortest Path changed: {was or "unknown"} -> {have}; building the flight data again')
            if not X.build(sp):
                keep(X.source_files(sp), sp, X.KEPT)
                done.append('ShortestPathForever')
    if not done:
        log('data sources: QuestieDB, ForeverDungeonJournal, GatherMate2_Data, WhatsTraining and Shortest Path unchanged')
    return done


if __name__ == '__main__':
    refresh_all(sys.argv[1] if len(sys.argv) > 1 else None)
