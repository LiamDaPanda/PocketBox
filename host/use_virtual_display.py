"""Make Sunshine stream the invisible "VDD by MTT" screen instead of the real monitor.

    python use_virtual_display.py          (switch on)
    python use_virtual_display.py --off    (stream the real monitor again)

While a stream runs, Sunshine switches the virtual screen on as an extra screen and launch_on_display.ps1
puts the game on it. Your windows and taskbar stay on the monitor. When the stream ends, Sunshine switches it off.
"""
import re, sys
from pathlib import Path
import register_games as sunshine

CONF = Path(r"C:\Program Files\Sunshine\config\sunshine.conf")
LOG = CONF.with_name("sunshine.log")
KEYS = ("output_name", "dd_configuration_option")


def virtual_display_id():
    """Sunshine lists the displays it sees in its log at every start."""
    text = LOG.read_text(encoding="utf-8", errors="replace")
    block = text[text.rfind("Currently available display devices"):]
    for device_id, name in re.findall(r'"device_id": "([^"]+)".*?"friendly_name": "([^"]*)"', block, re.S):
        if name == "VDD by MTT":
            return device_id
    sys.exit("Sunshine does not see the virtual display. Run install-virtual-display.ps1, then restart Sunshine.")


def main():
    # Saving replaces the whole file, so send every existing setting back with the change.
    config = dict(line.split(" = ", 1) for line in CONF.read_text(encoding="utf-8").splitlines() if " = " in line)
    for key in KEYS:
        config.pop(key, None)
    if "--off" not in sys.argv:
        config["output_name"] = virtual_display_id()
        # Switch it on as an extra screen only. Making it the main screen moves the taskbar and every window onto it.
        config["dd_configuration_option"] = "ensure_active"
    print(sunshine.call("/config", config))
    try:
        sunshine.call("/restart", {})
    except Exception:
        pass  # Sunshine drops the connection while it restarts
    print("ok:", {k: config.get(k, "(default)") for k in KEYS})


if __name__ == "__main__":
    main()
