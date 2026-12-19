"""Run the ArthasForever2 -> ForeverSquire converter by hand: what it carries, by owner, and how big.

    python squire/convert.py                 your saved file (replay.SAVED), sizes only
    python squire/convert.py --out FILE      also write the Data/Import.lua it would install
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from forever import squire_convert  # noqa: E402


def main(argv=None):
    import replay
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--file', default=str(replay.SAVED))
    ap.add_argument('--out')
    a = ap.parse_args(argv)
    result = squire_convert.convert_file(a.file)
    text = squire_convert.to_lua(result)
    total = 0
    for owner, n in squire_convert.sizes(result):
        total += n
        parts = ', '.join(sorted(result['buckets'][owner]))
        print(f'{owner:<18} {n / 1024:8.1f} KB  {parts}')
    print(f'{"all":<18} {len(text) / 1024:8.1f} KB  (from {Path(a.file).stat().st_size / 1e6:.1f} MB)')
    if a.out:
        Path(a.out).write_text(text, encoding='ascii')
        print('wrote', a.out)


if __name__ == '__main__':
    main()
