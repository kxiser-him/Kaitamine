"""Selection tests use synthetic tool output and never launch a simulator."""
import unittest

from select_simulator import select


class SimulatorSelectionTests(unittest.TestCase):
    def test_only_supported_available_phones(self):
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-17-10": [
                {"name": "iPhone 15", "udid": "AB-12", "isAvailable": True},
                {"name": "iPad", "udid": "CD-34", "isAvailable": True}],
            "com.apple.CoreSimulator.SimRuntime.iOS-18-0": [
                {"name": "iPhone 16", "udid": "EF-56", "isAvailable": False},
                {"name": "iPhone 16", "udid": "AC-12", "isAvailable": True}],
            "com.apple.CoreSimulator.SimRuntime.iOS-17-9": [
                {"name": "iPhone 14", "udid": "DC-34", "isAvailable": True}],
        }
        destinations = "\n".join("{ platform:iOS Simulator, id:" + uid + ", name:Device }"
                                  for uid in ["AB-12", "CD-34", "EF-56", "DC-34"])
        destinations += "\nIneligible destinations for the scheme:\n{ id:AC-12, error:missing SDK }"
        self.assertEqual(select(devices, destinations)[2], "AB-12")

    def test_no_destination_above_floor(self):
        devices = {"com.apple.CoreSimulator.SimRuntime.iOS-15-7": [
            {"name": "iPhone 13", "udid": "AA-00", "isAvailable": True}]}
        with self.assertRaisesRegex(ValueError, "No eligible iPhone"):
            select(devices, "{ id:AA-00 }")


if __name__ == "__main__":
    unittest.main()
