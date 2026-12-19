"""Choose the newest available iPhone runtime that Xcode can actually target."""
import json
import re
import sys
from pathlib import Path


def select(devices, destinations):
    eligible = destinations.split("Ineligible destinations", 1)[0]
    allowed = set(re.findall(r"\bid:\s*([A-Fa-f0-9-]+)\s*[,}]", eligible))
    choices = []
    for runtime, entries in devices.items():
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+(?:-\d+)*)", runtime)
        if not match:
            continue
        version = tuple(map(int, match[1].split("-")))
        if version < (16,):
            continue
        for device in entries:
            model = device.get("deviceTypeIdentifier", device["name"]).split(".")[-1]
            if model.startswith("iPhone") and device.get("isAvailable") and device.get("udid") in allowed:
                choices.append((version, device["name"], device["udid"]))
    if not choices:
        raise ValueError("No eligible iPhone Simulator. Check the JBApp destinations log and install an iOS 16+ runtime.")
    return max(choices)


if __name__ == "__main__":
    try:
        version, name, udid = select(json.loads(Path(sys.argv[1]).read_text())["devices"],
                                     Path(sys.argv[2]).read_text())
    except ValueError as error:
        sys.exit(str(error))
    print("Testing on", name, "iOS", ".".join(map(str, version)), udid, file=sys.stderr)
    print(udid)
