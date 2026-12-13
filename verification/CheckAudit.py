"""Run offline migration and scanner regression examples."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "skills/interfacer/scripts"))
from audit_interfacer import audit_source

examples = {
    'local x = Interfacer.State(0)': "I001",
    'Interfacer.Retrack()': "I001",
    'Flux.signal(0)': "I001",
    'Interfacer.signal(0)': "I001",
    'local x = { __REF = node }': "F001",
    'Interfacer.Untrack()': "F002",
    'Interfacer.Sync.Coins = 3': "F004",
    'const Items = Interfacer.CreateStore({})\ntable.insert(Items, 1)': "F006",
    'const Count = Interfacer.Signal(1)\nCount(nil)': "F007",
    'Interfacer.Effect(function() task.wait() end)': "F022",
    'Interfacer.Effect(function() return function() end end)': "F025",
}
for code, expected in examples.items():
    findings = audit_source("fixture", code)
    assert expected in {item.code for item in findings}, (code, findings)
    assert not audit_source("fixture", code, {expected}) or all(
        item.code != expected for item in audit_source("fixture", code, {expected})
    )
assert not audit_source("valid", """
-- Interfacer.State(0)
const Note = "Interfacer.signal(0)"
const Count: Interfacer.State<number> = Interfacer.Signal(0)
Interfacer.Cleanup(Count)
const Prev = Interfacer.Untrack(function() return Count() end)
Interfacer.New("Frame")({Interfacer.Attribute("Value", Prev)})
""")
print("AUDITOR PASS", len(examples), "diagnostic fixtures plus clean sample")
