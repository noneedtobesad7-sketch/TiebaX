#!/bin/bash
set -euo pipefail

python3 - <<'PY'
import json, os, subprocess, sys

def run(args):
    return subprocess.check_output(args, text=True)

runtimes = json.loads(run(["xcrun", "simctl", "list", "runtimes", "-j"]))["runtimes"]
ios = [item for item in runtimes if item.get("isAvailable") and "iOS" in item.get("name", "")]
if not ios:
    sys.exit("no available iOS simulator runtime")
runtime = ios[-1]["identifier"]

types = json.loads(run(["xcrun", "simctl", "list", "devicetypes", "-j"]))["devicetypes"]
iphones = [item for item in types if "iPhone" in item.get("name", "")]
if not iphones:
    sys.exit("no iPhone simulator device type")
device_type = iphones[-1]["identifier"]

devices = json.loads(run(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
udid = ""
for runtime_devices in devices.values():
    for device in runtime_devices:
        if device.get("name") == "TiebaX CI" and device.get("isAvailable", True):
            udid = device["udid"]
            break
    if udid:
        break

if not udid:
    udid = run(["xcrun", "simctl", "create", "TiebaX CI", device_type, runtime]).strip()

subprocess.run(["xcrun", "simctl", "boot", udid], check=False)
subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True)
print(f"Simulator {udid} runtime={runtime} type={device_type}")
github_env = os.environ.get("GITHUB_ENV")
if github_env:
    with open(github_env, "a", encoding="utf-8") as handle:
        handle.write(f"SIMULATOR_UDID={udid}\n")
PY
xcrun simctl list devices | sed -n '1,30p'
