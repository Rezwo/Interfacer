# Changelog

## v0.2.0-preview.1

- Resolve 27 type diagnostics reported by Roblox Studio in Interfacer's graph, clock, edit, inspection and layout modules.

- Replace the partial Flux port with the full 303c0604 runtime, network Sync, typed directives and callback-scoped tracking. This breaks previous callers.
- Load Primitives and Inspect on demand from the same Interfacer model. Rebuild modal dialogs with Presence and Overlay. Share Virtualizer geometry across keyed and reusable collections.
- Add the migration guide, audit rules, headless suites, compile-fail fixtures, two-client acceptance place and reproducible comparisons.

## Earlier public 0.5.2 port

- Port Flux v0.5.2 keyed mapping and mapper empty fallbacks, change-only listeners and signal bridging, merged property views, async pre-flush deduplication, flex configuration, layout scale and tween snapping.
- Keep the previous evaluator and Interfacer-specific extras unchanged in this checkpoint. Native acceptance and the full Flux sync are still pending.

- Expand abbreviated private store, mapping and asynchronous identifiers.
- Expand compact control flow and return bodies into readable multiline blocks.
- Preserve the public API and all 27 optimized instruction disassemblies.

## 0.1.0-preview.1

Initial public package export: the current Flux-derived Interfacer runtime, portable tests, strict exported types, scoped native construction, utilities, dialogs/exits and virtualized collections.

This release begins a new public history. It excludes the private research archive and example artwork. Upstream MIT attribution is preserved. No new performance qualification accompanies the export.
