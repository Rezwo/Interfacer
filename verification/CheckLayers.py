"""Verify the shipped Luau module graph and the two lazy boundaries."""
from pathlib import Path
import re

root = Path("src").resolve()
entry = root / "init.luau"
edges = {}
for path in root.rglob("*.luau"):
    body = path.read_text(encoding="utf-8")
    if path != root / "Type/Instances.luau" and not body.startswith("--!strict"):
        raise ValueError(f"{path} lacks strict mode")
    dependencies = set()
    for name in re.findall(r'require\("([^"]+)"\)', body):
        base = path.parent if path.name != "init.luau" else path.parent.parent
        target = (path.parent / name[6:] if name.startswith("@self/") else base / name).resolve()
        target = target / "init.luau" if target.is_dir() else target.with_suffix(".luau")
        if not target.is_file() or not target.is_relative_to(root):
            raise ValueError(f"{path} imports missing or external module {name}")
        dependencies.add(target)
    edges[path] = dependencies

seen = set()


def visit(path, stack, allowed):
    if path in stack:
        raise ValueError(f"Cycle at {path}")
    if path.relative_to(root).parts[0] in {"Inspect", "Primitives"} - allowed:
        raise ValueError(f"Unexpected eager dependency on {path}")
    if path not in seen:
        seen.add(path)
        for dependency in edges[path]:
            visit(dependency, stack | {path}, allowed)


for companion in ("Primitives", "Inspect"):
    target = root / companion / "init.luau"
    edges[entry].remove(target)
    if not re.search(rf'Load{companion} = function\(\)\s+return require\("@self/{companion}"\)\s+end',
                     entry.read_text(encoding="utf-8")):
        raise ValueError(f"Missing lazy loader for {companion}")
    seen.clear()
    visit(target, set(), {companion})
    if root / "Core.luau" not in seen:
        raise ValueError(f"{companion} must share Core")

seen.clear()
visit(entry, set(), set())
print("LAYERS PASS", len(seen), "core modules and two lazy namespaces")
