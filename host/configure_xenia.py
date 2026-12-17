"""Set the Xenia Canary options PocketBox needs. Usage: python configure_xenia.py [xenia-canary.config.toml]"""
import re, sys
from pathlib import Path

SETTINGS = {
    "gpu": '"d3d12"',           # best backend on AMD under Windows
    "hid": '"xinput"',          # the Xbox 360 pad that Sunshine/ViGEmBus creates
    "xma_decoder": '"old"',     # "new" can lose sound, then hang Dante's Inferno (game-compatibility #516)
    "apply_patches": "true",
    "vsync": "true",
    "framerate_limit": "60",    # game speed goes wrong above 60
    "discord": "false",
}
path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / "xenia" / "xenia-canary.config.toml"
text = path.read_text(encoding="utf-8")
for key, value in SETTINGS.items():
    text, n = re.subn(rf"(?m)^{key} = (\"[^\"]*\"|\S+)", f"{key} = {value}", text)
    if n != 1:
        sys.exit(f"{key}: expected once in {path}, found {n}. Start Xenia once to create its config.")
path.write_text(text, encoding="utf-8")
print("ok", path)
