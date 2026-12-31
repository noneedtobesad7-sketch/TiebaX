#!/bin/bash
set -euo pipefail

python3 - <<'PY'
import json, os, subprocess, sys, time

def run(args, check=True):
    result = subprocess.run(args, text=True, capture_output=True)
    if check and result.returncode != 0:
        sys.stderr.write(result.stderr or result.stdout)
        raise SystemExit(result.returncode or 1)
    return result

sdk = run(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"]).stdout.strip()
print(f"Simulator SDK {sdk}")

devices = json.loads(run(["xcrun", "simctl", "list", "devices", "available", "-j"]).stdout)["devices"]

def candidates():
    found = []
    for runtime_name, runtime_devices in devices.items():
        if "iOS" not in runtime_name:
            continue
        for device in runtime_devices:
            name = device.get("name", "")
            if not device.get("isAvailable", True):
                continue
            if not name.startswith("iPhone") or "6s" in name:
                continue
            score = 0
            if sdk and sdk in runtime_name:
                score += 10
            if "Pro" in name:
                score += 2
            found.append((score, runtime_name, device))
    found.sort(key=lambda item: item[0], reverse=True)
    return found

picked = candidates()
if not picked:
    raise SystemExit("no available iPhone simulator")

score, runtime_name, device = picked[0]
udid = device["udid"]
print(f"Using {device['name']} {udid} on {runtime_name}")

run(["xcrun", "simctl", "boot", udid], check=False)
run(["xcrun", "simctl", "bootstatus", udid, "-b"])

# xcodebuild sometimes starts before CoreSimulator publishes the destination.
ready = False
for attempt in range(12):
    shown = run(["xcodebuild", "-showdestinations", "-project", "TiebaX.xcodeproj", "-scheme", "TiebaX"], check=False)
    text = (shown.stdout or "") + (shown.stderr or "")
    if udid in text:
        ready = True
        break
    print(f"Destination {udid} not listed yet, retry {attempt + 1}")
    time.sleep(5)
    run(["xcrun", "simctl", "boot", udid], check=False)

if not ready:
    sys.stderr.write(text)
    raise SystemExit(f"xcodebuild cannot see simulator {udid}")

github_env = os.environ.get("GITHUB_ENV")
if github_env:
    with open(github_env, "a", encoding="utf-8") as handle:
        handle.write(f"SIMULATOR_UDID={udid}\n")
print(f"Ready {udid}")
PY
