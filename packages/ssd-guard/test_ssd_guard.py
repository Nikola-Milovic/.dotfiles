import plistlib
import subprocess
import unittest
from unittest.mock import patch

import ssd_guard as guard


def driver(name, count, whole=True):
    return {
        "Statistics": {"Bytes (Write)": count},
        "IORegistryEntryChildren": [{"BSD Name": name, "Whole": whole}],
    }


class DarwinDiskTests(unittest.TestCase):
    @patch("ssd_guard.os.path.exists", return_value=True)
    @patch("ssd_guard.subprocess.run")
    def test_only_physical_whole_ssds_with_their_own_smart_status(self, run, _):
        drivers = [
            {"Statistics": {"Bytes (Write)": 0}},
            driver("disk4", 200),  # mounted image
            driver("disk0", 300),  # physical HDD
            driver("disk2", 400, whole=False),
            driver("disk2", 500),
            driver("disk2", 600),
        ]

        def command(args, **kwargs):
            if args[0].endswith("/ioreg"):
                self.assertIn("-l", args)
                result = drivers
            elif args[1] == "list":
                self.assertIn("physical", args)
                result = {"WholeDisks": ["disk0", "disk2"]}
            elif args[-1] == "disk0":
                result = {"SolidState": False}
            else:
                result = {"SolidState": True, "SMARTStatus": "Verified", "MediaName": args[-1]}
            return subprocess.CompletedProcess(args, 0, plistlib.dumps(result))

        run.side_effect = command
        devices = guard.read_nvme_devices_darwin()
        self.assertEqual(len(devices), 1)
        disk = devices[0]
        self.assertEqual(
            (disk["name"], disk["model"], disk["smart"], disk["write_bytes"]),
            ("disk2", "disk2", "Verified", 500),
        )
        self.assertNotEqual(disk["history_key"], disk["name"])

    @patch("ssd_guard.notify")
    @patch("ssd_guard.sample_user_proc_writes", return_value={})
    @patch("ssd_guard.read_nvme_devices")
    def test_old_index_counters_do_not_trigger_a_write_burst(self, read, _, notify):
        disk = {
            "name": "disk0",
            "history_key": "iokit:disk0:123",
            "model": "SSD",
            "write_bytes": 100 * guard.GIB,
        }
        read.return_value = [disk]
        state = {"nvme_history": {"disk0": [{"ts": guard.time.time(), "bytes": 0}]}}
        guard.check_nvme_writes(state, guard.GIB, guard.GIB)
        notify.assert_not_called()
        disk["write_bytes"] += 2 * guard.GIB
        guard.check_nvme_writes(state, guard.GIB, guard.GIB)
        notify.assert_called_once()
        self.assertIn("disk0", notify.call_args.args[1])


if __name__ == "__main__":
    unittest.main()
