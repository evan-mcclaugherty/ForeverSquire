"""Build ForeverSquire's data from the source addons installed on this PC into the project (AddOns/ForeverSquire/Data),
the copy the app carries to every PC (squire/spec/data-plugs.md). Only what changed is built.

    python squire/build_data.py [AddOns folder]
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from forever import squire_sources  # noqa: E402

ADDONS = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')
DATA = ROOT / 'AddOns' / 'ForeverSquire' / 'Data'


AF2_DATA = ROOT / 'AddOns' / 'ArthasForever2' / 'Data'


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    addons = Path(argv[0]) if argv else ADDONS
    done = squire_sources.refresh(addons, DATA)
    import re
    for af2_name, name, source in squire_sources.STATIC:
        src = AF2_DATA / af2_name
        built = re.search(r"built = '([^']+)'", src.read_text(encoding='utf-8', errors='replace')[:20000])
        if squire_sources.copy_static(src, DATA / name, source, built.group(1) if built else '?'):
            print(f'{name} carried from {af2_name} ({source})')
            done.append(name)
    if not done:
        print('ForeverSquire data: every source unchanged')
    return 0


if __name__ == '__main__':
    sys.exit(main())
