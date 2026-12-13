"""Run the public frozen workload against two checkouts and two independent candidate copies."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PHASES = ["Construction", "Changed", "Equal", "Disposal", "Complete"]
DRIVER = """--!strict
const Workload = require("./FrozenWorkload")
const UI = require("./src")
for _, Size in { 500, 5000 } do
    Workload.Run(UI, "", Size, true)
    Workload.Run(UI, "", Size, false)
    const Costs = Workload.Run(UI, "", Size, false)
    for Phase, Seconds in Costs do
        print(Size, Phase, Seconds * 1000)
    end
end
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("upstream", type=Path)
    parser.add_argument("--trials", type=int, default=8)
    parser.add_argument("--luau", default="luau")
    args = parser.parse_args()
    if args.trials < 4 or args.trials % 4:
        parser.error("use a positive multiple of four trials for balanced order")
    cli = Path(shutil.which(args.luau) or args.luau).resolve(strict=True)
    sources = {"public": args.baseline, "flux": args.upstream, "candidate": ROOT, "repeat": ROOT}
    workload = (ROOT / "verification/FrozenWorkload.luau").read_text()
    results = {f"{size}.{phase}": {key: [] for key in sources}
               for size in (500, 5000) for phase in PHASES}
    with tempfile.TemporaryDirectory() as temp:
        for key, path in sources.items():
            dest = Path(temp) / key
            shutil.copytree(path / "src", dest / "src")
            body = workload
            if key == "public":
                body = body.replace("UI.Signal(", "UI.State(")
            if key == "flux":
                for name in ("Scope", "Signal", "Cleanup", "Effect", "Computed", "Flush"):
                    body = body.replace("UI." + name, "UI." + name.lower())
                body = body.replace(":Set(", ":set(")
            (dest / "FrozenWorkload.luau").write_text(body)
            (dest / "driver.luau").write_text(DRIVER)
        order = list(sources)
        for _ in range(args.trials):
            for key in order:
                output = subprocess.check_output([cli, "-O2", "driver.luau"], cwd=Path(temp) / key, text=True)
                for line in output.splitlines():
                    size, phase, value = line.split()
                    results[size + "." + phase][key].append(float(value))
            order = order[1:] + order[:1]
    report = {"luau_sha256": hashlib.sha256(cli.read_bytes()).hexdigest(),
              "trials": args.trials, "milliseconds_per_50000": {}}
    for case, groups in results.items():
        stats = {}
        for key, values in groups.items():
            assert len(values) == args.trials
            median = statistics.median(values)
            mad = statistics.median(abs(value - median) for value in values)
            stats[key] = {"median": round(median, 3), "mad": round(mad, 3)}
        report["milliseconds_per_50000"][case] = stats
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
