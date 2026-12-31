#!/bin/bash
set -euo pipefail

python3 - <<'PY'
import json, os, subprocess, sys

def run(args, check=True):
    result = subprocess.run(args, text=True, capture_output=True)
    if check and result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit(result.returncode)
    return result

runtimes = json.loads(run(["xcrun", "simctl", "list", "runtimes", "-j"]).stdout)["runtimes"]
ios = [item for item in runtimes if item.get("isAvailable") and "iOS" in item.get("name", "")]
if not ios:
    raise SystemExit("no available iOS simulator runtime")
runtime = ios[-1]["identifier"]

devices = json.loads(run(["xcrun", "simctl", "list", "devices", "available", "-j"]).stdout)["devices"]
udid = ""
# Prefer an already installed modern iPhone. Creating from the last device type
# can pick an obsolete model that the current runtime rejects.
for runtime_name, runtime_devices in devices.items():
    if "iOS" not in runtime_name:
        continue
    for device in runtime_devices:
        name = device.get("name", "")
        if device.get("isAvailable", True) and name.startswith("iPhone") and "6s" not in name:
            udid = device["udid"]
            print(f"Using existing simulator {name} {udid}")
            break
    if udid:
        break

if not udid:
    types = json.loads(run(["xcrun", "simctl", "list", "devicetypes", "-j"]).stdout)["devicetypes"]
    preferred = []
    for item in types:
        name = item.get("name", "")
        if "iPhone" not in name:
            continue
        if any(token in name for token in ("6s", "SE (1st", "iPhone 5", "iPhone 4")):
            continue
        preferred.append(item)
    if not preferred:
        raise SystemExit("no compatible iPhone simulator device type")
    last_error = ""
    for item in reversed(preferred):
        created = run(
            ["xcrun", "simctl", "create", "TiebaX CI", item["identifier"], runtime],
            check=False,
        )
        if created.returncode == 0 and created.stdout.strip():
            udid = created.stdout.strip()
            print(f"Created simulator {item['name']} {udid}")
            break
        last_error = created.stderr
    if not udid:
        raise SystemExit(last_error or "failed to create simulator")

boot = run(["xcrun", "simctl", "boot", udid], check=False)
if boot.returncode != 0 and "Unable to boot device in current state: Booted" not in (boot.stderr + boot.stdout):
    sys.stderr.write(boot.stderr)
run(["xcrun", "simctl", "bootstatus", udid, "-b"])
print(f"Booted {udid} runtime={runtime}")
github_env = os.environ.get("GITHUB_ENV")
if github_env:
    with open(github_env, "a", encoding="utf-8") as handle:
        handle.write(f"SIMULATOR_UDID={udid}\n")
PY
xcrun simctl list devices available | sed -n '1,40p'
