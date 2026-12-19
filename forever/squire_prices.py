"""ForeverSquire's prices, from the app's own store (squire/spec/data-plugs.md, the Prices plug): the house's prices and
the sales our own scans confirmed, by market and item key, written as the addon's Data/PriceData.lua while ForeverSquire is
installed. Only what decisions use is kept; the daily histories that make ArthasForever2's feed 15 MB are left out."""
import re
import time
from pathlib import Path

from forever import store
from forever.sync import lua_exact

ADDON = 'ForeverSquire'
# Each item's row, in this order (the plug names them again). False where the store has no value. soldDay (units a day
# x 100 his own scans confirmed, DATA-04b) and soldP (their median price) are the selling rules' (squire/spec/gold.md);
# new fields go at the end, so a row written before still reads. p5 (the fifth unit's price at the newest scan) and scans
# (the scans behind the price) are the flips' (AH-58's dips, AH-59a/b's 10 scans).
FIELDS = ('ref', 'normal', 'low7', 'lastday', 'trend', 'last', 'qty', 'listings', 'sellers', 'at', 'c',
          'sales7', 'sold7', 'soldDays', 'v', 'lvl', 'ilvl', 'q', 'cls', 'soldDay', 'soldP', 'p5', 'scans')


def target(game):
    folder = Path(game) / 'Interface' / 'AddOns' / ADDON
    return folder / 'Data' / 'PriceData.lua' if (folder / f'{ADDON}.toc').is_file() else None


def text(prices, candidates=None, now=None):
    """prices[market][item key] = the store's merged record (store.merged_prices); candidates[market] = the buy list."""
    rows, newest, n = {}, 0, 0
    for market, items in sorted(prices.items()):
        if store.market_key(market) != market:
            continue                                   # DATA-27: an aliased market's prices are its house's; no block of its own
        out = {}
        for key, p in items.items():
            out[str(key)] = [p.get(f) if p.get(f) is not None else False for f in FIELDS]
            newest = max(newest, int(p.get('at') or 0))
            n += 1
        rows[market] = out
    stamp = f'our scans {time.strftime("%Y-%m-%d %H:%M", time.localtime(newest)) if newest else "none"} ({n})'
    data = {'stamp': stamp, 'fields': list(FIELDS), 'markets': rows, 'candidates': candidates or {},
            'written': int(now or time.time())}
    return ('-- Source: ' + stamp + ' -- written by the ForeverSquire app (forever/squire_prices.py). Data only.\n'
            'local _, FS = ...\n'
            'FS.PriceData = ' + lua_exact(data) + '\n'
            'do local _, S = ...; S.dataStamps = S.dataStamps or {}; S.dataStamps["PriceData.lua"] = ' + lua_exact(stamp) + ' end\n')


# DATA-28 (12-04, after the auction house audit): the file is rewritten only when what it says changed. It was rewritten
# about every 5.5 minutes with nothing new (the server's feed came back new at each build), 8 MB under the running game.
# What only says when it was written is set aside in the comparison: the header line, the stamp and the "written" time.
STAMP_LINES = ('-- Source: ', 'do local _, S = ...; S.dataStamps')
STAMP_FIELDS = re.compile(r'\["(?:stamp|written)"\]=(?:"[^"]*"|\d+)')


def _steady(text):
    return [STAMP_FIELDS.sub('', line) for line in text.split('\n') if not line.startswith(STAMP_LINES)]


def same_text(path, text):
    """DATA-28: whether the file at `path` already says what `text` says, its stamps aside."""
    try:
        old = Path(path).read_text(encoding='utf-8', errors='replace')
    except OSError:
        return False
    return _steady(old) == _steady(text)


def maybe_write(game, db, markets, changed, log=print):
    """At the end of an app pass: written when ForeverSquire is installed and the prices changed (or the file is still the
    install's placeholder), and only when the new text says something the file does not (DATA-28). Returns the path
    written, or None."""
    out = target(game)
    if out is None:
        return None
    try:
        placeholder = 'FS.PriceData = {' not in out.read_text(encoding='utf-8', errors='replace')[:2000]
    except OSError:
        placeholder = True
    if not (changed or placeholder):
        return None
    from forever import analysis
    markets = sorted({m for m in markets if store.market_key(m) == m})     # DATA-27
    prices = {m: store.merged_prices(db, m) for m in markets}
    held, liquid = store.holdings(db), store.liquid_gold(db)
    candidates = {m: analysis.candidates(prices[m], held, liquid) for m in markets}
    body = text(prices, candidates)
    if not placeholder and same_text(out, body):
        log(f'ForeverSquire: {out.name} unchanged, not rewritten')
        return None
    tmp = out.with_suffix('.lua.new')
    tmp.write_text(body, encoding='utf-8')
    tmp.replace(out)
    log(f'ForeverSquire: wrote {out.name} ({sum(len(v) for v in prices.values())} prices)')
    return out
