"""Check XCTest discovery against the development baseline, including platform guards."""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


def verify(root, required):
    passed = set()
    for case in root.iter("testcase"):
        suite = case.attrib["classname"].split(".")[-1]
        name = suite + "/" + case.attrib["name"].split("(")[0]
        if any(case.find(tag) is not None for tag in ("failure", "error", "skipped")):
            raise ValueError(f"Test did not pass: {name}")
        passed.add(name)
    missing = required - passed
    if missing:
        raise ValueError("Missing baseline tests: " + ", ".join(sorted(missing)))
    return len(passed)


if __name__ == "__main__":
    required = set(Path(__file__).with_name("core-tests.txt").read_text().splitlines())
    if sys.platform != "linux":
        required.remove("PackageIntegrityTests/testNamedPipeRejectedWithoutAWriter")
        required.remove("PlanStoreTests/testProcessExitDuringAtomicWrite")
    if len(required) < 101:
        sys.exit("Incomplete test baseline")
    report = sys.argv[1]
    print(f"{report}: {verify(ET.parse(report).getroot(), required)} distinct XCTest cases passed")
