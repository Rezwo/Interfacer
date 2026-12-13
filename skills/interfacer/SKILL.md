---
name: interfacer
description: Build, migrate and review Roblox Luau using Interfacer at Flux revision 303c0604. Use for reactive state, components, directives, scoped cleanup, Sync, virtual collections, dialogs, Inspect and Interfacer performance or type regressions.
---

# Interfacer

Read [migration](references/migration.md) before porting old callers. Look up names in the [API index](references/api.md). Check exact signatures in the target checkout when available. Do not mix package generations.

1. Locate the shared Interfacer ModuleScript. Require it once per consumer. Load primitives and inspection through the public loaders.
2. Use strict Luau, descriptive PascalCase library names and typed props. Preserve Roblox event names and built-in functions. Include the specific owner and teardown path for every long-lived resource.
3. Derive values with Computed. Keep effects and validators synchronous. Register teardown with Cleanup. For lists use stable keys and guard asynchronous work against recycling.
4. Put authoritative Sync declarations and validation on the server. Keep user-specific writes scoped to the sender. Test with two clients.
5. For migrations, run `python scripts/audit_interfacer.py PATH --fail-on warning` relative to this skill. Use `--list-rules` or `--json` for triage. The scanner recognizes literal Interfacer spellings and common handles. Review findings against actual types. Aliases and dynamic keys may escape detection.
6. In the library repository, run the three Sert suites, SolverV2 type fixtures and model verification described in verification/ACCEPTANCE.md. For consuming projects run their own checks. Report skipped engine cases separately.
