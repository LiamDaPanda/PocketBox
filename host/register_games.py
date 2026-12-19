"""Register every Xbox 360 ISO in a folder as a Sunshine app that runs in Xenia Canary.

    python register_games.py [ISO_FOLDER ...]   (default: your Downloads folder)
    python register_games.py --test             (self-check, changes nothing)

Safe to run again: existing apps with the same name are updated, never duplicated.
"""
import argparse, base64, json, os, re, ssl, urllib.request
from pathlib import Path

API = "https://localhost:47990/api"
CREDS = Path(os.environ.get("LOCALAPPDATA", ".")) / "PocketBox" / "sunshine.json"
XENIA = Path(__file__).resolve().parents[2] / "xenia" / "xenia_canary.exe"
# Where the game partition can start in an Xbox disc image
LAUNCHER = Path(__file__).resolve().with_name("launch_on_display.ps1")
PARTITIONS = (0, 0x2080000, 0xFD90000, 0x18300000)


def is_xbox_iso(path):
    with open(path, "rb") as f:
        for start in PARTITIONS:
            f.seek(start + 0x10000)
            if f.read(20) == b"MICROSOFT*XBOX*MEDIA":
                return True
    return False


def title(path):
    """Dante's Inferno (USA, Europe) (En,Fr,Es).iso -> Dante's Inferno"""
    return re.sub(r"\s*[(\[][^)\]]*[)\]]", "", Path(path).stem).strip() or Path(path).stem


def call(route, body=None):
    c = json.loads(CREDS.read_text())
    auth = base64.b64encode(f"{c['user']}:{c['password']}".encode()).decode()
    req = urllib.request.Request(
        API + route,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": "Basic " + auth, "Content-Type": "application/json"})
    # Sunshine uses a self-signed certificate; this only ever talks to localhost.
    ctx = ssl._create_unverified_context()
    with urllib.request.urlopen(req, context=ctx, timeout=15) as r:
        return json.load(r)


def app_entry(iso, xenia, index):
    return {
        "name": title(iso), "index": index, "output": "",
        # The launcher puts the game on the invisible virtual screen when there is one.
        "cmd": f'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{LAUNCHER}" -Exe "{xenia}" -Iso "{iso}"',
        "working-dir": str(xenia.parent),
        "elevated": False, "auto-detach": False, "wait-all": True, "exit-timeout": 5,
        "exclude-global-prep-cmd": False, "prep-cmd": [], "detached": [], "image-path": "",
    }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("folders", nargs="*", type=Path, default=[Path.home() / "Downloads"])
    p.add_argument("--xenia", type=Path, default=XENIA)
    p.add_argument("--test", action="store_true")
    a = p.parse_args()
    if a.test:
        assert title("Dante's Inferno (USA, Europe) (En,Fr,Es).iso") == "Dante's Inferno"
        assert title("Halo 3 [NTSC].iso") == "Halo 3"
        e = app_entry(Path("C:/a b/G (EU).iso"), Path("C:/x/xenia_canary.exe"), -1)
        assert e["name"] == "G" and e["cmd"].count('"') == 6 and "launch_on_display.ps1" in e["cmd"]
        return print("ok")
    if not a.xenia.is_file():
        p.error(f"Xenia not found: {a.xenia}")

    known = {app["name"]: i for i, app in enumerate(call("/apps")["apps"])}
    isos = sorted({f.resolve() for d in a.folders for f in d.rglob("*")
                   if f.suffix.lower() == ".iso" and f.is_file()})
    for iso in isos:
        if not is_xbox_iso(iso):
            print(f"skip (not an Xbox disc): {iso.name}")
            continue
        name = title(iso)
        call("/apps", app_entry(iso, a.xenia.resolve(), known.get(name, -1)))
        # Sunshine re-sorts its list after every save, so read the positions again.
        known = {app["name"]: i for i, app in enumerate(call("/apps")["apps"])}
        print(f"registered: {name}")


if __name__ == "__main__":
    main()
