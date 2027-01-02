"""Apply the saved Karabiner shortcuts without replacing unrelated settings."""

import argparse
import json
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path


BACKUP = Path(__file__).resolve().parent / "backup"
LOCAL = Path.home() / ".config/karabiner"
PREVIOUS_DESCRIPTION = "Dotfiles - Ctrl+A/C/V/W/T/L to Command"
MODIFIER_KEY = "com.apple.keyboard.modifiermapping.1452-591-0"


def save_local_backup(name, data):
    directory = LOCAL / "backups"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        dir=directory, prefix=name.stem + "-", suffix=name.suffix, delete=False
    ) as f:
        f.write(data)
    print(f"Saved previous settings to {f.name}")


def apply_shortcuts():
    path = (LOCAL / "karabiner.json").resolve()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    original = path.read_bytes() if path.exists() else None
    updated = (BACKUP / "karabiner.json").read_bytes()
    template = json.loads(updated)
    source = template["profiles"][0]
    saved_rules = source["complex_modifications"]["rules"]

    if original is not None:
        config = json.loads(original)
        profiles = config.setdefault("profiles", [])
        if not profiles:
            profiles.append(source)
        else:
            active = next((p for p in profiles if p.get("selected")), profiles[0])
            rules = active.setdefault("complex_modifications", {}).setdefault("rules", [])
            for rule in saved_rules:
                names = {rule["description"]}
                if rule["description"] == "Dotfiles - Ctrl to Command shortcuts":
                    names.add(PREVIOUS_DESCRIPTION)
                for index, existing in enumerate(rules):
                    if existing.get("description") in names:
                        rules[index] = rule
                        break
                else:
                    rules.append(rule)

        if config == json.loads(original):
            print("Karabiner shortcuts already match the backup.")
            return
        updated = (json.dumps(config, indent=4, ensure_ascii=False) + "\n").encode()
        save_local_backup(path, original)

    # Karabiner watches this file. Publish only the complete JSON.
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        new_file = Path(tmp) / path.name
        new_file.write_bytes(updated)
        new_file.chmod(0o600)
        new_file.replace(path)
    print(f"Applied Karabiner shortcuts to {path}")


def current_modifiers():
    prefs = subprocess.check_output(["defaults", "-currentHost", "export", "-g", "-"])
    return plistlib.loads(prefs).get(MODIFIER_KEY)


def apply_modifiers():
    # The ANSI virtual keyboard shares its IDs with an Apple USB keyboard.
    services = plistlib.loads(subprocess.check_output(
        ["ioreg", "-a", "-r", "-c", "IOHIDEventService"]
    ))
    devices = [d for d in services if d.get("VendorID") == 1452 and d.get("ProductID") == 591]
    if not devices or not all(d.get("Product", "").startswith("Karabiner ") for d in devices):
        raise SystemExit(
            "Skipped modifier changes. Enable Karabiner's ANSI virtual keyboard and "
            "disconnect any Apple keyboard with the same IDs before retrying."
        )

    path = BACKUP / "macos-virtual-keyboard.plist"
    desired = plistlib.loads(path.read_bytes())[MODIFIER_KEY]
    previous = current_modifiers()
    if previous == desired:
        print("Virtual keyboard modifiers already match the backup.")
        return
    if previous is not None:
        save_local_backup(path, plistlib.dumps({MODIFIER_KEY: previous}))

    # Update just this device's preference, leaving input source hotkeys alone.
    subprocess.run([
        "defaults", "-currentHost", "write", "-g", MODIFIER_KEY,
        plistlib.dumps(desired).decode(),
    ], check=True)
    if current_modifiers() != desired:
        raise SystemExit("Failed to verify the virtual keyboard modifier settings.")

    # Reconnect the virtual keyboard so macOS reloads its modifier map.
    service = f"gui/{os.getuid()}/org.pqrs.service.agent.Karabiner-Console-User-Server-v3"
    if subprocess.run(["launchctl", "kickstart", "-k", service]).returncode:
        print("Restart Karabiner-Elements to load the new modifier settings.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--with-modifiers", action="store_true",
                        help="Also restore the macOS ANSI virtual keyboard modifier map.")
    args = parser.parse_args()
    apply_shortcuts()
    if args.with_modifiers:
        apply_modifiers()
