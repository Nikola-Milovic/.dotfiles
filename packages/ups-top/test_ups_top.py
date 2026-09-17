import subprocess
import unittest
from unittest.mock import patch

import ups_top


class DashboardTests(unittest.TestCase):
    def test_eaton_readings(self):
        screen = ups_top.render({
            "ups.model": "Ellipse ECO 1200", "ups.status": "OL CHRG",
            "ups.realpower": "230", "ups.load": "24", "battery.charge": "100",
            "battery.runtime": "1050", "output.voltage": "230.0",
        }, "eaton@127.0.0.1")
        for value in ["230 W", "24%", "100%", "0h 17m 30s", "On mains / Charging", "230 V"]:
            self.assertIn(value, screen)

    def test_missing_or_invalid_readings(self):
        for value in [None, "NaN", "inf", "-1", "bad"]:
            data = {} if value is None else {"ups.realpower": value}
            self.assertEqual(ups_top.measurement(data, "ups.realpower", "W"), "unavailable")
        self.assertIn("unavailable", ups_top.render({}, "test"))
        self.assertIn("120%", ups_top.bar({"ups.load": "120"}, "ups.load"))

    def test_battery_warning(self):
        self.assertIn("ON BATTERY / LOW BATTERY", ups_top.render({"ups.status": "OB LB"}, "test"))

    @patch("ups_top.subprocess.run")
    def test_read(self, run):
        run.return_value = subprocess.CompletedProcess([], 0, "ups.realpower: 230\n", "SSL notice")
        self.assertEqual(ups_top.read_ups("test"), {"ups.realpower": "230"})
        self.assertEqual(run.call_args.args[0], ["upsc", "test"])
        run.return_value = subprocess.CompletedProcess([], 1, "", "Data stale")
        with self.assertRaisesRegex(RuntimeError, "Data stale"):
            ups_top.read_ups("test")


if __name__ == "__main__":
    unittest.main()
