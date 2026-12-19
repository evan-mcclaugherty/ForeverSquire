"""Build, package, publish, invite and install the Windows application.

    python build_app.py                 build dist/ArthasForever.exe (one file, no console, addon inside)
    python build_app.py --check         build, then run the .exe once headless
    python build_app.py --publish       build, upload to the server and announce on the dev channel (the player's copy)
    python build_app.py --publish --release             the same, and release it to the stable channel every
                                                        invited friend follows, in the same run (the player's copy first)
    python build_app.py --publish --channel stable      stable only (a hotfix for everyone without touching dev)
    Every --publish first bumps the patch version in forever/app.py (0.7.23 -> 0.7.24): a copy takes an
    update only when the announced version is newer than its own. --keep-version skips the bump.
    python build_app.py --channel-of "Robin stable"      move an invite between channels (dev | stable)
    python build_app.py --install       also refresh your own copy in Documents\\Arthas Forever
    python build_app.py --invite Robin   register an invite for Robin on the server, build a copy with the
                                        invite inside, zip it as ArthasForever-for-Robin.zip, open the folder
    python build_app.py --copy-for Robin  rebuild Robin's personal zip on the invite he already has
    python build_app.py --list | --revoke Robin | --rebind Robin      manage invites on the server
    python build_app.py --admin Robin [--off]         make an invite an admin on the server (index with invites, backups)
    python build_app.py --keygen        make the Ed25519 update-signing keypair once: the private key goes next to the
                                        SSH key (publish.json "sign_key"), the public key into build/defaults.json

Needs `pip install pyinstaller lupa pillow pystray cryptography`. publish.json: host, user, key (SSH),
secret (the retail feed path, no longer used by Forever), api_secret (the Forever path) and sign_key
(the update-signing private key file; never in the repo). The server address and the update public
key are baked into every build as defaults.json; a personal build also carries the invite, so a
friend types nothing. The published update build carries no invite: updates keep the invite already
on the PC. --publish signs "version|url|size|sha256" and writes the signature into app.json; a copy
with the public key baked in refuses an announcement without a valid signature.
"""
import base64
import hashlib
import json
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
from forever.app import APP_VERSION, announcement_message, install_self  # noqa: E402

GUIDE = 'CONTRIBUTOR-GUIDE.md'
README = 'READ ME FIRST.txt'
README_TEXT = """Arthas Forever {version}{for_whom}

1. Double-click ArthasForever.exe, right here inside the zip is fine.
   Windows may show "Windows protected your PC": click "More info", then "Run anyway". Once only.
2. Click "Yes" to install. It copies itself to Documents\\Arthas Forever, puts a shortcut on the
   desktop and in the Start menu, and starts with Windows in the tray.
3. That is it. The World of Warcraft: Forever addon installs itself. Start the game, or type
   /reload if it is running. /af opens the addon's window.

This copy is yours: the server ties it to the first computer it runs on, so passing it on does
nothing for anyone else. The program lives in the system tray (the little frost star by the
clock); right-click it to open or quit. It keeps itself and the addon up to date.

CONTRIBUTOR-GUIDE.md has the rest: what it sends, what it never sends, and what to do if something is off.
"""
SERVER_PY = '/opt/arthas/forever_server.py'
SERVER_DATA = '/var/lib/arthas/forever'
PUB_DIR = '/srv/arthas/forever-pub'


def publish_config():
    try:
        return json.loads((ROOT / 'publish.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {}


def api_base(cfg):
    return f'http://{cfg["host"]}/{cfg["api_secret"]}/api' if cfg.get('host') and cfg.get('api_secret') else ''


# Update signing ------------------------------------------------------------------------------------
SIGN_KEY_NAME = 'arthas-forever-update.key'


def save_publish_config(cfg):
    (ROOT / 'publish.json').write_text(json.dumps(cfg, indent=1), encoding='utf-8')


def load_private_key(cfg):
    from cryptography.hazmat.primitives import serialization
    path = cfg.get('sign_key')
    if not path:
        raise SystemExit('publish.json has no sign_key: run `python build_app.py --keygen` once.')
    try:
        return serialization.load_pem_private_key(Path(path).read_bytes(), password=None)
    except (OSError, ValueError) as exc:
        raise SystemExit(f'cannot read the update-signing key {path}: {exc}')


def public_key_b64(cfg):
    """The baked update key, from the private key file named in publish.json; '' when there is none."""
    from cryptography.hazmat.primitives import serialization
    if not cfg.get('sign_key'):
        return ''
    pub = load_private_key(cfg).public_key()
    return base64.b64encode(pub.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)).decode('ascii')


def sign_announcement(cfg, announce):
    """The base64 Ed25519 signature over version|url|size|sha256 (forever.app.announcement_message)."""
    return base64.b64encode(load_private_key(cfg).sign(announcement_message(announce).encode('utf-8'))).decode('ascii')


def keygen(cfg=None, path=None, force=False):
    """Make the keypair. The private key is written next to the SSH key (or at `path`) with the
    owner-only permission the SSH key has; publish.json learns its path; build/defaults.json gets
    the public key so every build from now on bakes it in. Refuses to overwrite without force."""
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    cfg = cfg if cfg is not None else publish_config()
    if path is None:
        if not cfg.get('key'):
            raise SystemExit('publish.json has no SSH key path to put the signing key beside; pass --keygen <file>')
        path = Path(cfg['key']).parent / SIGN_KEY_NAME
    path = Path(path)
    if path.exists() and not force:
        raise SystemExit(f'{path} exists; every copy out there trusts it. Delete it yourself if you really want a new one.')
    key = Ed25519PrivateKey.generate()
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(pem)
    cfg['sign_key'] = str(path)
    save_publish_config(cfg)
    pub = public_key_b64(cfg)
    defaults = ROOT / 'build' / 'defaults.json'
    try:
        data = json.loads(defaults.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        data = {'feed': api_base(cfg)}
    data['update_key'] = pub
    defaults.parent.mkdir(exist_ok=True)
    defaults.write_text(json.dumps(data), encoding='utf-8')
    print(f'update-signing key written to {path}; public key {pub} baked into {defaults}')
    return path, pub


def ssh(cfg, command):
    args = ['ssh', '-i', cfg['key'], '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', f'{cfg.get("user", "ubuntu")}@{cfg["host"]}', command]
    done = subprocess.run(args, capture_output=True, text=True)
    if done.returncode != 0:
        raise SystemExit(f'server command failed: {(done.stderr or done.stdout).strip()}')
    return done.stdout.strip()


def build(invite=None, name=None):
    exe = ROOT / 'dist' / 'ArthasForever.exe'
    if exe.exists():
        try:
            exe.unlink()
        except PermissionError:
            # 11-22 ("stop having me publish release ... just do it for me on every fix"): his own app running from
            # dist holds the file. Windows lets a running .exe be renamed, so it is moved aside and the build goes on
            # (nothing he runs is stopped); a later build removes it once it is free.
            import time
            aside = exe.with_name(f'ArthasForever.running-{int(time.time())}.exe')
            try:
                exe.rename(aside)
                print(f'dist\\ArthasForever.exe is in use (your running app): moved aside to {aside.name}')
            except OSError:
                raise SystemExit('dist\\ArthasForever.exe is in use: close the running Arthas Forever window, then build again.')
    for d in ('build', 'dist'):
        shutil.rmtree(ROOT / d, ignore_errors=True)
    (ROOT / 'build').mkdir()
    cfg = publish_config()
    defaults = ROOT / 'build' / 'defaults.json'
    data = {'feed': api_base(cfg)}
    update_key = public_key_b64(cfg)
    if update_key:
        data['update_key'] = update_key
    if invite:
        data['invite'], data['name'] = invite, name or ''
    defaults.write_text(json.dumps(data), encoding='utf-8')
    cmd = [sys.executable, '-m', 'PyInstaller', '--noconfirm', '--clean', '--onefile', '--windowed',
           '--name', 'ArthasForever', '--icon', str(ROOT / 'arthas.ico'),
           '--add-data', f'{ROOT / "AddOns"};AddOns', '--add-data', f'{ROOT / "arthas.ico"};.', '--add-data', f'{ROOT / "arthas.png"};.',
           '--add-data', f'{ROOT / GUIDE};.', '--add-data', f'{defaults};.',
           # ForeverSquire's sources (forever/squire_sources.py) build GatherData on every PC: GatherMate2's node
           # names come from the kept copy where GatherMate2 itself is not installed (11-28)
           '--add-data', f'{ROOT / "sources" / "gathermate2" / "AddOns" / "GatherMate2"};sources/gathermate2/AddOns/GatherMate2',
           # OTHER-18: the app's plans run ForeverSquire in the desk game (squire/tests/harness.py and its fakes)
           *[x for f in [ROOT / 'squire' / 'tests' / 'harness.py', *sorted((ROOT / 'squire' / 'tests').glob('fake*.lua'))]
             for x in ('--add-data', f'{f};squire/tests')],
           '--hidden-import', 'unittest',
           '--hidden-import', 'lupa.lua51', '--hidden-import', 'cryptography.hazmat.primitives.asymmetric.ed25519', '--collect-all', 'pystray',
           '--paths', str(ROOT),
           '--distpath', str(ROOT / 'dist'), '--workpath', str(ROOT / 'build'), '--specpath', str(ROOT / 'build'),
           str(ROOT / 'forever' / 'app.py')]
    subprocess.run(cmd, check=True)
    print(f'built {exe} ({exe.stat().st_size // 1024} KB), version {APP_VERSION}, server {data["feed"] or "none"}, update key {"baked in" if update_key else "NONE (updates unsigned)"}'
          + (f', invite for {name}' if invite else ''))
    return exe


def package(exe, for_whom=None, open_folder=False):
    safe = re.sub(r'[^A-Za-z0-9]+', '-', for_whom or '').strip('-')
    target = ROOT / 'dist' / (f'ArthasForever-for-{safe}.zip' if safe else f'ArthasForever-{APP_VERSION}.zip')
    with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as z:
        z.write(exe, exe.name)
        z.writestr(README, README_TEXT.format(version=APP_VERSION, for_whom=f' for {for_whom}' if for_whom else '').replace('\n', '\r\n'))
        z.write(ROOT / GUIDE, GUIDE)
    print(f'packaged {target} ({target.stat().st_size // 1024} KB)')
    if open_folder and sys.platform == 'win32':
        subprocess.Popen(['explorer', '/select,', str(target)])
    return target


def publish(exe, channel='dev'):
    """dev: every build, for the player's own copy. stable: what invited friends receive. Each channel has
    its own file on the server and its own announcement, so a dev build never touches stable."""
    cfg = publish_config()
    host, key, secret = cfg['host'], cfg['key'], cfg['api_secret']
    name = 'ArthasForever.exe' if channel == 'stable' else f'ArthasForever-{channel}.exe'
    announce_file = 'app.json' if channel == 'stable' else f'app-{channel}.json'
    url = f'http://{host}/{secret}/{name}'
    subprocess.run(['scp', '-i', key, '-o', 'BatchMode=yes', str(exe), f'{cfg.get("user", "ubuntu")}@{host}:/tmp/{name}'], check=True)
    digest = hashlib.sha256(exe.read_bytes()).hexdigest()
    info = {'version': APP_VERSION, 'url': url, 'addon': addon_version(), 'size': exe.stat().st_size, 'sha256': digest}
    info['sig'] = sign_announcement(cfg, info)     # refuses to publish without the key: baked-in copies would refuse the update
    announce = json.dumps(info)
    # The new file is put beside the old one and renamed over it: a download in progress gets the
    # whole old file or the whole new one, never half of each.
    out = ssh(cfg, f'sudo install -o arthas -g arthas -m 644 /tmp/{name} {PUB_DIR}/{name}.new && '
                   f'sudo mv -f {PUB_DIR}/{name}.new {PUB_DIR}/{name} && '
                   f"echo '{announce}' | sudo tee {SERVER_DATA}/{announce_file} >/dev/null && sudo chown arthas:arthas {SERVER_DATA}/{announce_file} && "
                   f"echo {channel}")
    print(f'published {url} to the {channel} channel\nserver announces ({out}): {announce}')
    return url


def invite(name):
    cfg = publish_config()
    code = ssh(cfg, f'sudo -u arthas python3 {SERVER_PY} --data {SERVER_DATA} invite "{name}"')
    if not re.match(r'^[0-9a-f]{24}$', code):
        raise SystemExit(f'unexpected reply from the server: {code}')
    print(f'invite for {name}: {code}')
    exe = build(invite=code, name=name)
    return package(exe, for_whom=name, open_folder=True)


def copy_for(name):
    """A fresh personal copy on the invite someone already has (bound computer unchanged)."""
    cfg = publish_config()
    code = ssh(cfg, f'sudo -u arthas python3 {SERVER_PY} --data {SERVER_DATA} code "{name}"')
    if not re.match(r'^[0-9a-f]{24}$', code):
        raise SystemExit(f'no live invite named {name!r}')
    exe = build(invite=code, name=name)
    return package(exe, for_whom=name, open_folder=True)


def manage(command, ident=None):
    cfg = publish_config()
    arg = f' "{ident}"' if ident else ''
    print(ssh(cfg, f'sudo -u arthas python3 {SERVER_PY} --data {SERVER_DATA} {command}{arg}'))


def bump_version(path=None):
    """The next patch version into forever/app.py before a publish. The copies take an update only
    when the announced version is newer than theirs: a release that changed the addon but not the
    version (0.7.23 with addon 0.11.48 over 0.7.23 with 0.11.35, 2026-11-07) reached nobody."""
    global APP_VERSION
    path = Path(path) if path else ROOT / 'forever' / 'app.py'
    src = path.read_text(encoding='utf-8')
    m = re.search(r"^APP_VERSION = '(\d+)\.(\d+)\.(\d+)'$", src, re.M)
    if not m:
        raise SystemExit('APP_VERSION not found in ' + str(path))
    new = f'{m[1]}.{m[2]}.{int(m[3]) + 1}'
    path.write_text(src.replace(m[0], f"APP_VERSION = '{new}'"), encoding='utf-8')
    APP_VERSION = new
    print(f'version {m[1]}.{m[2]}.{m[3]} -> {new}: every publish is an update the copies take (--keep-version to skip)')
    return new


def stamp_squire_version(version):
    """OTHER-17 (11-29): ForeverSquire's .toc version is the app's, so every release is newer than the copy in each game
    (the app installs an addon only when its version is newer, install_addon.ADDONS)."""
    toc = ROOT / 'AddOns' / 'ForeverSquire' / 'ForeverSquire.toc'
    raw = toc.read_bytes().decode('utf-8')
    new = re.sub(r'(?m)^## Version:.*?(\r?)$', lambda m: f'## Version: {version}{m.group(1)}', raw, count=1)
    if new != raw:
        toc.write_bytes(new.encode('utf-8'))
        print(f'ForeverSquire version {version}')


def addon_version():
    for line in (ROOT / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').read_text(encoding='utf-8').splitlines():
        if line.startswith('## Version:'):
            return line.split(':', 1)[1].strip()
    return None


def main(argv):
    def value(flag):
        if flag in argv:
            i = argv.index(flag)
            rest = [a for a in argv[i + 1:] if not a.startswith('--')]
            return ' '.join(rest).strip()
        return None
    if '--keygen' in argv:
        keygen(path=value('--keygen') or None, force='--force' in argv)
        return 0
    if '--list' in argv:
        return manage('list')
    if '--admin' in argv:
        who = value('--admin') or input('Whose invite becomes admin? ').strip()
        return manage('admin', f'{who}" "{"off" if "--off" in argv else "on"}')
    if '--channel-of' in argv:
        who = value('--channel-of')
        name, chan = who.rsplit(' ', 1)
        return manage('channel', f'{name}" "{chan}')
    for flag in ('--revoke', '--rebind'):
        if flag in argv:
            who = value(flag) or input(f'Whose invite to {flag[2:]}? ').strip()
            return manage(flag[2:], who)
    if '--copy-for' in argv:
        name = value('--copy-for') or input('Whose copy to rebuild? ').strip()
        copy_for(name)
        return 0
    if '--invite' in argv:
        name = value('--invite') or input('Name of the friend: ').strip()
        if not name:
            return 2
        invite(name)
        return 0
    if '--publish' in argv and '--keep-version' not in argv:
        bump_version()
    if '--publish' in argv:
        stamp_squire_version(APP_VERSION)                    # OTHER-17: every release reaches her ForeverSquire
    exe = build()
    if '--check' in argv:
        # Smart App Control sometimes refuses the first run of a brand-new unsigned file while it
        # looks it up, then allows it. Give it a few tries before calling the build bad.
        import time
        for attempt in range(1, 6):
            try:
                r = subprocess.run([str(exe), '--check'])
                break
            except OSError as exc:
                print(f'--check attempt {attempt}: Windows refused to run the new file ({exc}); retrying in 10 s')
                time.sleep(10)
        else:
            raise SystemExit('Windows Application Control keeps blocking the new .exe; nothing published.')
        print(f'--check exit code {r.returncode}')
        if r.returncode:
            return r.returncode
    if '--zip' in argv:
        package(exe, open_folder=True)
    if '--publish' in argv:
        # Every publish goes to the player's own channel; --release sends the same build on to stable too.
        channels = [value('--channel') or 'dev']
        if '--release' in argv and 'stable' not in channels:
            channels.append('stable')
        for channel in channels:
            publish(exe, channel)
        if '--release' in argv:
            print('released: The player and everyone invited get this build')
    if '--install' in argv:
        target = install_self(exe, autostart=True)
        print(f'installed {target} with shortcuts on the desktop and in the Start menu, starting with Windows')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
