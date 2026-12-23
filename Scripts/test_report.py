import unittest
import xml.etree.ElementTree as ET

from check_report import verify


class ReportTests(unittest.TestCase):
    def test_extra_or_duplicate_tests_cannot_mask_missing_case(self):
        root = ET.fromstring('<testsuite><testcase classname="X" name="a"/>'
                             '<testcase classname="X" name="a"/>'
                             '<testcase classname="X" name="new"/></testsuite>')
        with self.assertRaisesRegex(ValueError, "X/b"):
            verify(root, {"X/a", "X/b"})

    def test_skipped_or_failed_case_does_not_count(self):
        for tag in ("skipped", "failure", "error"):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                verify(ET.fromstring(f'<testcase classname="X" name="a"><{tag}/></testcase>'), {"X/a"})

    def test_accept_qualified_and_unqualified_names(self):
        root = ET.fromstring('<testsuite><testcase classname="TestModule.X" name="a()"/>'
                             '<testcase classname="Y" name="b"/></testsuite>')
        self.assertEqual(verify(root, {"X/a", "Y/b"}), 2)


if __name__ == "__main__":
    unittest.main()
