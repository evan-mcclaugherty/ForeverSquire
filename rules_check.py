"""The rule checker (OTHER-14), for adding rules: where the book stands, and what a rule touches.

    python rules_check.py              # how many rules are built, and what is left by step
    python rules_check.py SELL-05      # the rule's text, where the code cites it, and the rules that
                                       # cite the same files' neighbours (a new rule's possible clashes)

The full check (coverage, the never-lists, the known disagreements) is the test suite:
    python -m unittest discover -s tests2 -q
"""
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ADDON = ROOT / 'AddOns' / 'ArthasForever2'
RULE_ID = re.compile(r'(?<![A-Za-z-])([A-Z]{2,8}-\d{2}[a-z]?)(?![0-9])')


def book():
    body = (ROOT / 'RULES.md').read_text(encoding='utf-8').split('\n## Retired')[0]
    return {m.group(1): m.group(2).strip() for m in re.finditer(r'^- \*\*([A-Z]+-\d+[a-z]?)\*\* (.*)$', body, re.M)}


def citations():
    out = defaultdict(list)          # id -> [(file, line number)]
    for f in sorted(ADDON.rglob('*.lua')):
        if f.name == 'GuideData.lua':
            continue
        for n, line in enumerate(f.read_text(encoding='utf-8', errors='replace').splitlines(), 1):
            for rid in RULE_ID.findall(line):
                out[rid].append((f.relative_to(ROOT).as_posix(), n))
    return out


def later():
    out = {}
    for line in (ROOT / 'tests2' / 'rules_later.txt').read_text(encoding='utf-8').splitlines():
        if line.strip() and not line.startswith('#'):
            rid, step, reason = line.split(None, 2)
            out[rid] = (step, reason)
    return out


def summary():
    b, c, l = book(), citations(), later()
    built = [r for r in b if r in c]
    print(f'{len(b)} rules in RULES.md: {len(built)} built, {len(l)} for later')
    steps = Counter(step for step, _ in l.values())
    for step in sorted(steps):
        print(f'  step {step}: {steps[step]}' if step != '-' else f'  nothing to build: {steps[step]}')
    loose = [r for r in b if r not in c and r not in l]
    if loose:
        print('Neither built nor listed for later:', ' '.join(loose))


def one(rid):
    b, c = book(), citations()
    if rid not in b:
        print(f'{rid} is not in RULES.md')
        return 1
    print(f'{rid} {b[rid]}\n')
    where = c.get(rid, [])
    if not where:
        print('Not built yet.')
        return 0
    print('Built in:')
    for f, n in where:
        print(f'  {f}:{n}')
    files = {f for f, _ in where}
    near = Counter()
    for other, places in c.items():
        if other != rid and other in b:
            for f, _ in places:
                if f in files:
                    near[other] += 1
    if near:
        print('\nRules built in the same files (check these for clashes):')
        print('  ' + ' '.join(r for r, _ in near.most_common(30)))
    return 0


if __name__ == '__main__':
    sys.exit(one(sys.argv[1]) if len(sys.argv) > 1 else summary())
