"""Verify the shipped model, source identities, behavior, and optional build and type gates."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
PROJECTS = (".", "packages/primitives", "packages/inspect")
PYTHON = sys.executable


def run(*args, expected=(), allow_errors=False):
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf-8", errors="replace")
    if (result.returncode and not allow_errors) or any(t not in result.stdout for t in expected):
        print(result.stdout[-5000:])
        raise SystemExit("Failed: " + " ".join(map(str, args)))
    return result.stdout


def verify_files():
    for name in ("DISTRIBUTION", "SOURCE_IDENTITIES"):
        files = json.loads(Path(f"verification/{name}.json").read_text())["sha256"]
        for relative, expected in files.items():
            path = Path(relative).resolve()
            if not path.is_relative_to(ROOT) or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
                raise SystemExit(f"Invalid manifest entry or hash mismatch at {relative}")
        if name == "SOURCE_IDENTITIES":
            if set(files) != {p.as_posix() for p in Path("src").rglob("*") if p.is_file()}:
                raise SystemExit("Source inventory has changed")
        print(name, "PASS", len(files), "files", flush=True)


def analyze(scratch):
    run(PYTHON, "tools/sert.py", "fetch")
    mapping = scratch / "sourcemap.json"
    lint = ["luau-lsp", "analyze", "--flag:LuauSolverV2=true",
            "--definitions=.sert/types/globalTypes.d.luau", f"--sourcemap={mapping}"]
    run("rojo", "sourcemap", "network.project.json", "-o", mapping)
    run(*lint, "verification/network")
    run("rojo", "sourcemap", "default.project.json", "-o", mapping)
    run(*lint, "src")
    fixtures = sorted(p for root in PROJECTS for p in (Path(root) / "test/types").rglob("*.luau"))
    expected = {(path.resolve(), i) for path in fixtures
                for i, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1)
                if "-- expect-error" in line}
    output = run(*lint, *[p.as_posix() for p in fixtures], allow_errors=True)
    diagnostics = re.findall(r"^(.+?\.luau)(?: \[.*?\])?\((\d+),\d+\): TypeError:", output, re.M)
    actual = {(Path(path).resolve(), int(number)) for path, number in diagnostics}
    if not expected or actual != expected or len(diagnostics) != output.count("Error:"):
        print(output[:1200])
        raise SystemExit(f"Type diagnostics differ at {list(expected ^ actual)[:12]}")
    print("SOLVER V2 PASS", len(fixtures), "fixtures and", len(expected), "negative lines", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luau", default=os.environ.get("LUAU_CLI", "luau"))
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--hashes-only", action="store_true")
    group.add_argument("--full", action="store_true")
    args = parser.parse_args()
    cli = Path(shutil.which(args.luau) or args.luau).resolve()
    os.chdir(ROOT)
    os.environ["PYTHONUTF8"] = "1"
    verify_files()
    if args.hashes_only:
        print("Runtime checks skipped")
        return
    if not cli.is_file():
        parser.error("Provide --luau or set LUAU_CLI")
    os.environ["PATH"] = str(cli.parent) + os.pathsep + os.environ["PATH"]
    print("Luau SHA256", hashlib.sha256(cli.read_bytes()).hexdigest())
    for check in ("CheckStyle", "CheckLayers", "CheckAudit"):
        print(run(PYTHON, f"verification/{check}.py").strip())
    print(run(PYTHON, "verification/CheckModel.py", "dist/Interfacer.rbxm").strip(), flush=True)
    counts = json.loads(Path("verification/HEADLESS.json").read_text())
    for project in PROJECTS:
        case = counts[project]
        output = run(PYTHON, "tools/sert.py", "--root", project, "run", "-j", "1")
        match = re.search(r"(\d+) passed.*?(\d+) failed.*?(\d+) skipped", output)
        if not match or tuple(map(int, match.groups())) != (case["passed"], 0, case["skipped"]):
            raise SystemExit(f"Unexpected suite result in {project}\n{output[-1000:]}")
        print(project, match[0], flush=True)
    cases = [
        ("test/standalone.luau", ["standalone ok"]),
        ("packages/inspect/test/standalone.luau", ["standalone inspect ok"]),
        ("verification/CoreCounts.luau", ["COUNTS PASS: 9"]),
        ("verification/FluxV052LiveGraph.luau", ["DEEP LIVE GRAPH PASS"]),
        ("verification/FluxV052GraphHeight.luau", ["LIVE HEIGHT CHANGE PASS"]),
        ("verification/FluxV052Graph.luau", ["DEEP DORMANT PASS", "COMPUTED PREVIOUS AND SAFE RESET PASS", "DYNAMIC DEPENDENCIES AND DISPOSAL PASS"]),
        ("verification/FluxV052Mapping.luau", ["FLUX V052 MAPPING PASS"]),
        ("verification/FluxV052Signals.luau", ["FLUX V052 SIGNALS PASS"]),
        ("verification/FluxV052Async.luau", ["FLUX V052 ASYNC PASS"]),
        ("verification/FluxV052Merge.luau", ["FLUX V052 MERGE PASS"]),
        ("verification/FluxV052Mount.luau", ["FLUX V052 MOUNT PASS"]),
        ("verification/FluxV052TypedUI.luau", ["FLUX V052 TYPED UI PASS"]),
        ("verification/FluxV052Store.luau", ["FLUX V052 STORE PASS"]),
        ("verification/FluxV052ClockMotion.luau", ["FLUX V052 CLOCK MOTION PASS"]),
    ]
    for script, markers in cases:
        run(cli, "-O2", script, expected=markers)
    print("REGRESSIONS PASS", len(cases), "scripts including all nine workload phases", flush=True)
    if args.full:
        run("stylua", "--check", "src")
        with tempfile.TemporaryDirectory(dir=ROOT / ".sert") as directory:
            scratch = Path(directory)
            analyze(scratch)
            run("rojo", "build", "network.project.json", "-o", scratch / "Sync.rbxl")
            model = scratch / "Interfacer.rbxm"
            run("rojo", "build", "default.project.json", "-o", model)
            print(run(PYTHON, "verification/CheckModel.py", model).strip())
            for project in PROJECTS:
                run(PYTHON, "tools/sert.py", "--root", project, "studio", "--check")
            print("Studio projects and two-client fixture built")
    print("DISTRIBUTION PASS. Native Studio execution and timing are separate.")


if __name__ == "__main__":
    main()
