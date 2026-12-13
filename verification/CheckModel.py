"""Read the LZ4 RBXM subset emitted by the pinned Rojo and check the complete model tree."""
from pathlib import Path
import json
import struct
import sys


def decompress(data, size):
    output = bytearray()
    position = 0

    def length(n):
        nonlocal position
        if n == 15:
            while True:
                byte = data[position]
                position += 1
                n += byte
                if byte != 255:
                    break
        return n

    while position < len(data):
        token = data[position]
        position += 1
        literals = length(token >> 4)
        output.extend(data[position:position + literals])
        position += literals
        if position == len(data):
            break
        distance = int.from_bytes(data[position:position + 2], "little")
        position += 2
        if not 0 < distance <= len(output):
            raise ValueError("Invalid LZ4 offset")
        count = length(token & 15) + 4
        while count:
            take = min(count, distance)
            start = len(output) - distance
            output.extend(output[start:start + take])
            count -= take
    if len(output) != size:
        raise ValueError("Incorrect LZ4 block length")
    return output


class Reader:
    def __init__(self, data):
        self.data = data
        self.pos = 0

    def read(self, size):
        self.pos += size
        if self.pos > len(self.data):
            raise ValueError("Truncated model")
        return self.data[self.pos-size:self.pos]

    def uint(self):
        return int.from_bytes(self.read(4), "little")

    def string(self):
        return self.read(self.uint()).decode("utf-8").replace("\r\n", "\n")

    def references(self, count):
        # Four interleaved byte planes of big-endian zigzag encoded deltas.
        planes = [self.read(count) for _ in range(4)]
        current = 0
        for parts in zip(*planes):
            value = int.from_bytes(bytes(parts), "big")
            current += (value >> 1) ^ -(value & 1)
            yield current


def decode(path):
    model = Reader(path.read_bytes())
    if model.read(16) != b"<roblox!\x89\xff\r\n\x1a\n\x00\x00":
        raise ValueError("Unexpected RBXM format")
    classes, instances = model.uint(), model.uint()
    model.read(8)
    groups, nodes, parents = {}, {}, {}
    while True:
        kind = model.read(4)
        packed, size = model.uint(), model.uint()
        model.read(4)
        data = Reader(decompress(model.read(packed), size) if packed else model.read(size))
        if kind == b"INST":
            group, name = data.uint(), data.string()
            data.read(1)
            ids = list(data.references(data.uint()))
            groups[group] = ids
            for key in ids:
                nodes[key] = {"Class": name}
        elif kind == b"PROP":
            ids, name = groups[data.uint()], data.string()
            if name in ("Source", "Name", "Value"):
                if data.read(1) != b"\x01":
                    raise ValueError("Expected string property")
                for key in ids:
                    nodes[key][name] = data.string()
        elif kind == b"PRNT":
            data.read(1)
            count = data.uint()
            children = list(data.references(count))
            parents = dict(zip(children, data.references(count)))
        elif kind == b"END\x00":
            break
    if len(groups) != classes or len(nodes) != instances or nodes.keys() != parents.keys():
        raise ValueError("Model instance counts disagree")
    for key, node in nodes.items():
        seen, parts = set(), []
        while key != -1:
            if key in seen:
                raise ValueError("Model parent cycle")
            seen.add(key)
            parts.append(nodes[key]["Name"])
            key = parents[key]
        yield "/".join(reversed(parts)), node["Class"], node.get("Source", node.get("Value"))


def check(path):
    expected = {}
    for file in Path("src").rglob("*.luau"):
        name = file.parent if file.name == "init.luau" else file.with_suffix("")
        key = "/".join(("Interfacer", *name.parts[1:]))
        expected[key] = ("ModuleScript", file.read_text(encoding="utf-8"))
    license_text = Path("LICENSE.Flux.md").read_text(encoding="utf-8")
    project = json.loads(Path("default.project.json").read_text())
    if project["tree"]["FluxLicense"]["$properties"]["Value"] != license_text:
        raise ValueError("Project license differs")
    expected["Interfacer/FluxLicense"] = ("StringValue", license_text)
    count = len(expected)
    for name, kind, value in decode(path):
        if expected.pop(name, None) != (kind, value):
            raise ValueError("Unexpected instance or stale content at " + name)
    if expected:
        raise ValueError("Missing instances: " + str(list(expected)))
    print("MODEL PASS", count - 1, "ModuleScripts and exact FluxLicense")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
