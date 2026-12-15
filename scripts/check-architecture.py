#!/usr/bin/env python3
"""Check the resolved Amgi workspace after tuist install."""

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


PROJECTS = {"AmgiApp", "AmgiFeatures", "AmgiReader", "AmgiUI", "AnkiBridge"}


def dependencies(target):
    for edge in target["dependencies"]:
        if "target" in edge:
            yield edge["target"]["name"]
        elif "project" in edge:
            yield edge["project"]["target"]
        elif "xcframework" in edge:
            yield Path(edge["xcframework"]["path"]).stem


def reachable(edges, start):
    seen = set()
    pending = [start]
    while pending:
        name = pending.pop()
        if name not in seen:
            seen.add(name)
            pending.extend(edges.get(name, ()))
    return seen


def violations(graph):
    projects = {p["name"]: p["targets"] for p in graph["projects"][1::2]}
    missing = PROJECTS - projects.keys()
    if missing:
        yield f"Missing Tuist projects: {sorted(missing)}"
        return
    targets = {k: v for p in PROJECTS for k, v in projects[p].items()}
    edges = {name: set(dependencies(t)) for name, t in targets.items()}
    required = {"AmgiWidget", "WidgetFeature", "ReaderDictionary", "ReaderFeature", "RootFeature", "AmgiApp"}
    if required - targets.keys():
        yield f"Missing targets: {sorted(required - targets.keys())}"
    widget = reachable(edges, "AmgiWidget")
    if "WidgetFeature" not in widget:
        yield "AmgiWidget must link WidgetFeature"
    engine = (set(projects["AnkiBridge"]) - {"AnkiKit"}) | {"AnkiRustLib", "ReaderDictionary"}
    for root in ("AmgiWidget", "WidgetFeature"):
        forbidden = reachable(edges, root) & engine
        if forbidden:
            yield f"{root} reaches engine targets: {sorted(forbidden)}"

    scheme = next(s for s in graph["workspace"]["schemes"] if s["name"] == "AmgiApp")
    registered = {t["target"]["name"] for t in scheme["testAction"]["targets"] if not t["isSkipped"]}
    for name, target in sorted(targets.items()):
        if target["product"] in {"unit_tests", "ui_tests"} and name not in registered:
            yield f"{name} is not enabled in the AmgiApp test action"
        if target["product"] == "ui_tests" or "ReaderDictionary" not in reachable(edges, name):
            continue
        flags = target.get("settings", {}).get("base", {}).get("OTHER_SWIFT_FLAGS", {})
        if "-cxx-interoperability-mode=default" not in flags.get("string", {}).get("_0", "").split():
            yield f"{name} reaches ReaderDictionary without C++ interoperability"


def main():
    app = Path(__file__).resolve().parents[1] / "AmgiApp"
    with TemporaryDirectory() as folder:
        subprocess.run(["tuist", "graph", "--path", str(app), "--format", "json", "--no-open",
                        "--skip-external-dependencies", "--output-path", folder], check=True)
        graph = json.loads((Path(folder) / "graph.json").read_text())
    errors = list(violations(graph))
    for error in errors:
        print(error, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
