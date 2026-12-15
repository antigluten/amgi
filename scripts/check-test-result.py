#!/usr/bin/env python3
"""Check one local Xcode test run and its expected target or suite selectors."""

import argparse
import json
import subprocess
import sys


def read_result(bundle, section):
    return json.loads(subprocess.check_output([
        "xcrun", "xcresulttool", "get", "test-results", section, "--path", bundle
    ]))


def test_cases(nodes, target=None):
    for node in nodes:
        owner = node["name"] if node["nodeType"].endswith("test bundle") else target
        if node["nodeType"] == "Test Case":
            yield f"{owner}/{node['nodeIdentifier']}", node["result"]
        yield from test_cases(node.get("children", []), owner)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle")
    parser.add_argument("selectors", nargs="+", metavar="Target[/Suite]")
    args = parser.parse_args()
    summary = read_result(args.bundle, "summary")
    tests = read_result(args.bundle, "tests")
    passed = {name for name, result in test_cases(tests["testNodes"]) if result == "Passed"}
    print(f"{summary['result']}: {summary['passedTests']} passed, {summary['failedTests']} failed, "
          f"{summary['skippedTests']} skipped, {summary['expectedFailures']} expected failures")
    for issue in summary["testFailures"]:
        print(issue.get("testName", "Unassociated issue"), file=sys.stderr)
    missing = [selector for selector in args.selectors
               if not any(name.startswith(selector + "/") for name in passed)]
    if missing:
        print(f"No passing tests for: {', '.join(missing)}", file=sys.stderr)
    return int(bool(missing or summary["result"] != "Passed" or summary["testFailures"]
                    or not summary["passedTests"] or summary["failedTests"] or summary["skippedTests"]
                    or summary["expectedFailures"]))


if __name__ == "__main__":
    sys.exit(main())
