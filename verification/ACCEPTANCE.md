# Verification at 303c0604

The headless and build checks pass. Native acceptance remains open. The verification machine had Roblox Player and no Roblox Studio executable. No Studio behavior or frame-time claim follows from the build checks.

| Sert project | Passed headless | Engine only |
| --- | ---: | ---: |
| Core | 649 | 11 |
| Primitives | 179 | 66 |
| Inspect | 38 | 12 |
| Total | 866 | 89 |

## Reproduce

Use Python 3.11+ with Luau 0.749, Rojo 7.7.1, StyLua 2.6.0 and luau-lsp 1.70.1 on PATH. The bootstrapper verifies Sert 0.4.0 with each project's lock. From a clean checkout run the following.

```sh
python verify_distribution.py --luau /path/to/luau --full
```

The default checks distribution and source identities, styles, module boundaries, auditor examples, model contents, suite counts, two standalone runs and twelve regression scripts. The retained FluxV052 scripts exercise older semantic regressions against the new API. CoreCounts checks nine exact calculation, callback and write counts. Full verification additionally runs StyLua, SolverV2 on production, network and 19 type fixtures (209 expected failing lines), builds the three Studio projects and network place, rebuilds the model and checks all 68 ModuleScripts, paths, sources and MIT value. The generated engine class inventory in src/Type/Instances.luau retains upstream's nocheck directive. The other runtime modules use strict mode.

```sh
python tools/sert.py run -j 1
python tools/sert.py --root packages/primitives run -j 1
python tools/sert.py --root packages/inspect run -j 1
python tools/sert.py bench tools/bench.luau
python verification/CheckModel.py dist/Interfacer.rbxm
```

Use these individual commands during development. Review source diffs before refreshing SOURCE_IDENTITIES.json and DISTRIBUTION.json. The latter covers all tracked files except itself. The hashes-only mode skips runtime testing. EXPORT_AUDIT.json, STYLE_CLEANUP.json and FLUX_V052_PORT.md describe previous checkpoints.

## Native checks still required

Run the following on a Studio host. Record Studio version, signal behavior, client/server outcomes and skips. Repeat with immediate and deferred engine events. Check for script errors, orphan UI, stuck focus, stale callbacks and leaked connections.

```sh
python tools/sert.py studio --mode play --clients 2
python tools/sert.py --root packages/primitives studio --suite ui
python tools/sert.py --root packages/inspect studio --suite ui
rojo build network.project.json -o build/Sync.rbxl
```

Open Sync.rbxl in Studio. Start Server & Clients with two clients. Wait for SYNC SERVER PASS and a SYNC CLIENT PASS from each client. The fixture checks initial readiness, shared state, per-player replacements, optimistic rejection, rollback and isolation. Also run the packaged model from ReplicatedStorage. Check for zero Sync remotes before first use, one shared pair after declaration, correct late join behavior and clean disconnects. Test modal focus restoration with keyboard, touch and gamepad. Scroll and resize both variable-height collections under UIScale, hide and restore their ScreenGui, then destroy their owner. The two HiddenIdle cases require real CanvasPosition changes with no hidden reconciliations.

## Performance

[PERFORMANCE.json](PERFORMANCE.json) records 12 balanced trials per variant, including an independent repeat of the candidate. Each process runs exact assertions, warmup and timing with Luau -O2. Each size processes 50,000 bindings in total. The driver adapts only the workload call spellings for each checkout. Medians and median absolute deviations are in milliseconds. Use public base 7741f3d and Flux 303c0604 as the two input directories.

```sh
python tools/compare.py /path/to/public-base /path/to/pinned-flux --trials 12
```

| Batch size | Public base | Flux | Interfacer | Repeat |
| --- | ---: | ---: | ---: | ---: |
| 500 | 136.385 | 162.063 | 159.886 | 161.639 |
| 5,000 | 140.334 | 165.627 | 166.175 | 168.285 |

Complete time rose about 17–18% against the previous public base. Construction accounted for most of the difference, rising from 84.8 to 107.3 ms and 86.4 to 111.1 ms respectively. Disposal was faster. Candidate medians were within 2% of the pinned upstream total. These measurements cover the headless graph workload only. Profile construction and real rendering separately before claiming an improvement.
