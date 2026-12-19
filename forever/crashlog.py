"""OTHER-14i (11-23, the player after an ACCESS_VIOLATION box: "debug sent, hopefully the debug is setup to find stuff like
this"): the game's own crash logs (Errors/*.txt, written by WoW when it crashes), read short for a debug report:
when, what, in which module (the address the crash stopped at, against the log's own module list), on which thread,
how long in the world, and which addons were loaded. A game crash leaves nothing in the addon's saved file, so this
is the only trace of one.
"""
import re
import time
from pathlib import Path

CRASH_KEEP = 5            # the newest crash logs a report carries (ours)
CRASH_DAYS = 14           # and none older (ours)

_MODULE = re.compile(r'DBG-MODULE<([0-9a-fA-F]+) ([0-9a-fA-F]+) "([^"]*)"')
_THREAD = re.compile(r'--- Thread ID: (\d+)(?:, Name: [^-\n]*)?(?: \[Current Thread\])? ---\n((?:DBG-ADDR<[^\n]*\n?)*)')


def summarize(path):
    """One crash log as a dict, or None when it cannot be read."""
    try:
        txt = Path(path).read_text(encoding='utf-8', errors='replace')
    except OSError:
        return None

    def first(pattern):
        m = re.search(pattern, txt)
        return m.group(1).strip() if m else None

    out = {'file': Path(path).name, 'kind': 'Crash' if '_Crash_' in Path(path).name else 'Error',
           'time': first(r'Time:\s+(.*)'), 'exception': first(r'Exception: (.*)'),
           'thread': first(r'ThreadID: (\d+)'), 'inWorld': first(r'Time in World\(hh:mm:ss\): ([\d:]+)'),
           'session': first(r'Session Time\(hh:mm:ss\): ([\d:]+)'), 'exeBuilt': first(r'Exe Built: (.*)'),
           'reloads': first(r'<UIReloads> (\d+)'), 'luaErrors': first(r'<LuaErrors> (\d+)'),
           'character': first(r'<Character\.Info\.Class> (.*)'),
           'addons': re.findall(r'<Set\.Addons\.All\.Loaded> (.*)', txt)}
    mods = [(int(a, 16), int(s, 16), n) for a, s, n in _MODULE.findall(txt)]
    rip = first(r'RIP=([0-9A-Fa-f]+)')
    if not rip:
        m = re.search(r'The instruction at "0x([0-9a-fA-F]+)"', txt)
        rip = m.group(1) if m else None
    if rip:
        r = int(rip, 16)
        for a, s, n in mods:
            if a <= r < a + s:
                out['module'], out['offset'] = n, hex(r - a)
                break
        else:
            out['module'] = 'an unlisted module'
    # the crashing thread: does its stack run through the game's own code (Wow.exe), where addons' Lua runs?
    for tid, frames in _THREAD.findall(txt):
        if tid == out['thread']:
            out['gameThread'] = 'Wow.exe' in frames
            break
    return out


def recent(game, keep=CRASH_KEEP, days=CRASH_DAYS, now=None):
    """The newest crash logs of the game folder, newest first, at most `keep` and none older than `days`."""
    if not game:
        return []
    folder = Path(game) / 'Errors'
    try:
        files = sorted(folder.glob('*.txt'), key=lambda f: f.stat().st_mtime, reverse=True)
    except OSError:
        return []
    cutoff = (now or time.time()) - days * 86400
    out = []
    for f in files:
        try:
            if f.stat().st_mtime < cutoff:
                break
        except OSError:
            continue
        s = summarize(f)
        if s:
            out.append(s)
        if len(out) >= keep:
            break
    return out


def lines(crashes):
    """The report's lines for a list of summaries."""
    out = []
    for c in crashes or []:
        where = c.get('module') or '?'
        if c.get('offset'):
            where += ' +' + c['offset']
        note = ''
        if (c.get('module') or '').lower() == 'wow_loader.dll':
            note = " (WoW: Forever's own loader, not an addon)"
        thread = 'the game thread' if c.get('gameThread') else 'a side thread (not where addons run)'
        if c.get('gameThread') is None:
            thread = 'thread ' + str(c.get('thread'))
        addons = c.get('addons') or []
        out.append(f"{c.get('time') or c.get('file')}: {c.get('kind')}: {(c.get('exception') or '')[:90]}")
        out.append(f"    in {where}{note}, on {thread}; {c.get('inWorld') or '?'} in the world"
                   f" ({c.get('reloads') or '?'} reloads, {c.get('luaErrors') or '0'} Lua errors), "
                   f"{len(addons)} addons loaded{'' if addons else ' (none: at start-up)'}")
    return out
