"""Desktop buy candidates from the merged feed (contract section 6).

The rules are the retail project's, measured there (ArthasMarket/analysis.py and pricing.py) and
adapted to a copper economy; the reasons are copied with each constant. Everything here is pure:
prices in, candidates out, so the tests can feed it a feed row and read the verdict.
"""
from . import store

# How deep the dip must be. Retail buys nothing over 75% of its 14-day normal (DIP_MAX_OF_NORMAL),
# 70% for dear items, after the audit of 18 October on 584 lots: under 60% made +124%, 60-70% +22%,
# 70-80% +3% on the most gold of any band, and 75-80% was the weak part every week. Forever's feed
# is thinner and its "usual" is the 7-day lower quartile (low7), already below the normal, so the
# line is 70% of that: a stricter test than retail's against a lower bar.
SWING_MAX_OF_USUAL = .70
# A dip, not a new price (retail 17 October). Replayed on every hour of every commodity that trades:
# 7-day normal alone, 5,584 buys, 6% lost money, 1.2 days held; 14-day normal with the last day still
# 85% of it, 3,450 buys, 1% lost money, 0.6 days, more than twice the gold per day. A price that has
# sat low for the whole last day is where the market has gone, not a moment's discount.
NEW_PRICE_SHARE = .85
# No recovery in sight (retail pricing.py NO_RECOVERY_TREND): a history falling 25% or more from its
# first half to its second is a market moving down, and a cheap price in it is tomorrow's dear one.
NO_RECOVERY_TREND = -25
# Trust: a price with one or two sellers behind it is someone's asking price, not a market (retail
# min_listings, "Market depth"). How many people's scans stand behind a price never counts (AH-59b, 11-19:
# "its just me and my partner playing the game so scans from 2 different people really don't make sense";
# 11-26: "That should have nothing to do with any decisions we make at all").
MIN_SELLERS = 3
MIN_HISTORY_DAYS = 3
# The slice of a day's sales a buy may take: 10%, growing as the dip deepens (retail DIP_SHARES):
# among buys under 70% of normal, those that took 10-25% of a day's sales returned +36% and 25-50%
# +38%, against +27% at 5-10%; the bigger slice of a good dip did better, not worse.
BASE_SHARE = .10
DIP_SHARES = ((.50, .50), (.70, .25))
# Sizing against everything held: 20% of liquid gold in one key (the sizing stance), never more
# than 200 units of anything.
POSITION_SHARE = .20
MAX_UNITS = 200
# Minimum profit per trade scaled to liquid gold: max(10 silver, 0.2% of liquid) (contract section 5).
MIN_PROFIT_FLOOR = 100      # a silver: the account had 22 silver on 2026-11-09; the share lifts it
MIN_PROFIT_SHARE = .002
# A flip: the second price level sits at least this far above the cheapest after the cut, so the
# cheap units can be bought and relisted into the ladder as it stands.
FLIP_SPREAD = .25
FLIP_UNITS = 5          # the ladder prices the fifth unit: that many are known to be at or under p5
CUT = .05               # the house's cut on a sale (the neutral house takes 15%; the addon knows which)


def gold(copper):
    """Copper as the addon writes gold: 1.20g, 35s, 7c."""
    copper = int(copper or 0)
    if copper >= 10000:
        return f'{copper / 10000:.2f}g'
    if copper >= 100:
        return f'{copper / 100:.0f}s'
    return f'{copper}c'


def min_profit(liquid):
    return max(MIN_PROFIT_FLOOR, int((liquid or 0) * MIN_PROFIT_SHARE))


def dip_share(price, normal):
    """The share of a day's sales a buy at this price may take (retail dip_share)."""
    if not normal or not price:
        return BASE_SHARE
    for under, share in DIP_SHARES:
        if price <= normal * under:
            return max(BASE_SHARE, share)
    return BASE_SHARE


def daily_sales(rec):
    """Units a day from the feed's speed (units per hour x 100), None when unknown."""
    v = rec.get('v')
    return None if v is None else v / store.VEL_SCALE * 24


def history_days(rec):
    h = rec.get('h')
    if isinstance(h, str):
        return len({d for d, *_ in store.history_points(h)})
    if isinstance(h, list):
        return len({int(p[0]) for p in h if p})
    return 0


def trusted(rec):
    """The reason a row cannot be trusted, or None."""
    # The full scan names no owners, and the server stores the missing count as 0: every row read
    # "0 sellers" (2026-11-09). Nobody sells what is listed, so 0 is unknown: the listings stand in.
    sellers = rec.get('sellers') or rec.get('listings') or 0
    if sellers < MIN_SELLERS:
        return f'{sellers} seller(s); {MIN_SELLERS} needed'
    if history_days(rec) < MIN_HISTORY_DAYS:
        return f'{history_days(rec)} day(s) of history; {MIN_HISTORY_DAYS} needed'
    return None


def size(rec, unit, liquid, price_for_share=None):
    """Units to buy: a share of a day's sales, capped by the position limit and MAX_UNITS."""
    sales = daily_sales(rec)
    if not sales or sales <= 0:
        return 0, 'no sales speed yet'
    share = dip_share(price_for_share or unit, rec.get('normal'))
    qty = int(sales * share)
    if liquid:
        qty = min(qty, int(liquid * POSITION_SHARE // max(unit, 1)))
    qty = min(qty, MAX_UNITS)
    return qty, f'{share:.0%} of {sales:.0f}/day'


def candidates(prices, holdings=None, liquid=None, cut=CUT, horizons=('swing', 'flip')):
    """[{key, qty, maxUnit, target, horizon, why, expect, depth, atUnits}, ...] best first.
    prices: {key: feed row} for one market; holdings: {key: units held}; liquid: copper across the
    characters, or None when unknown (then only the 10-silver floor and MAX_UNITS limit a buy)."""
    holdings = holdings or {}
    floor = min_profit(liquid)
    out = []
    for key, rec in prices.items():
        p5, low7 = rec.get('p5') or 0, rec.get('low7')
        if p5 <= 0 or trusted(rec):
            continue
        normal, lastday, trend, p20 = rec.get('normal'), rec.get('lastday'), rec.get('trend'), rec.get('p20')
        held = holdings.get(key, 0)
        # Swing: a dip under the usual price, sold back at the usual price when it recovers.
        if 'swing' in horizons and low7 and p5 <= low7 * SWING_MAX_OF_USUAL:
            if normal and lastday and lastday < normal * NEW_PRICE_SHARE:
                continue    # a new price, not a dip
            if trend is not None and trend <= NO_RECOVERY_TREND:
                continue    # no recovery in sight
            qty, sized = size(rec, p5, liquid)
            if qty <= 0 or held >= qty:
                continue
            profit = (int(low7 * (1 - cut)) - p5) * qty
            if profit < floor:
                continue
            why = (f'{gold(p5)} is {p5 / low7:.0%} of the usual {gold(low7)}'
                   + (f'; last day {lastday / normal:.0%} of normal' if normal and lastday else '')
                   + (f'; trend {trend:+d}%' if trend is not None else '')
                   + f'; {sized}; {rec.get("sellers")} sellers')
            out.append({'key': key, 'qty': qty, 'maxUnit': p5, 'target': int(low7), 'horizon': 'swing', 'why': why,
                        'expect': profit, 'depth': int(rec.get('qty') or 0), 'atUnits': min(FLIP_UNITS, int(rec.get('qty') or FLIP_UNITS))})
            continue
        # Flip: the ladder itself pays. The cheapest units bought at p5 relist at p20 and clear.
        if 'flip' in horizons and p20 and p20 * (1 - cut) >= p5 * (1 + FLIP_SPREAD):
            qty, sized = size(rec, p5, liquid, price_for_share=p5)
            qty = min(qty, FLIP_UNITS)
            if qty <= 0 or held >= qty:
                continue
            profit = (int(p20 * (1 - cut)) - p5) * qty
            if profit < floor:
                continue
            why = f'{gold(p5)} for the first {qty}, the next level {gold(p20)} ({p20 / p5:.2f}x); {sized}; {rec.get("sellers")} sellers'
            out.append({'key': key, 'qty': qty, 'maxUnit': p5, 'target': int(p20), 'horizon': 'flip', 'why': why,
                        'expect': profit, 'depth': int(rec.get('qty') or 0), 'atUnits': qty})
    out.sort(key=lambda c: (-c['expect'], c['key']))
    return out
