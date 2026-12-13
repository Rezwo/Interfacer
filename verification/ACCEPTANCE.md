# Verification at 303c0604

Roblox Studio 0.750.0.7502041 passed the source-based Play suites and the two-client Sync fixture on Windows. Some cases run on both server and client.

| Sert project | Headless passes | Headless skips | Studio server passes | Studio client passes |
| --- | ---: | ---: | ---: | ---: |
| Core | 649 | 11 | 8 | 3 |
| Primitives | 179 | 66 | 42 | 67 |
| Inspect | 38 | 12 | 12 | 12 |
| Total | 866 | 89 | 62 | 82 |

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

## Studio verification

The three Play suites passed 144 executions with zero failures or skips. The gamepad dismissal fixture uses a mounted screen, and the reflection check reads the PascalCase CFrame type. Visibility, layout, selection and destruction tests allow Roblox to deliver deferred events before asserting the result.

Sert 0.4.0 uses the client count to decide how many reports to expect. Its Play launch produced one local client here. Use one client with Sert and Studio's Server & Clients mode for the separate multiplayer fixture.

```sh
python tools/sert.py studio --mode play --clients 1
python tools/sert.py --root packages/primitives studio --suite ui --clients 1
python tools/sert.py --root packages/inspect studio --suite ui --clients 1
rojo build network.project.json -o build/Sync.rbxl
```

Open Sync.rbxl in Studio. Start Server & Clients with two clients. Wait for SYNC SERVER PASS and a SYNC CLIENT PASS from each client. The fixture checks initial readiness, shared state, per-player replacements, optimistic rejection, rollback and isolation. The run produced all three pass markers.

The packaged model passed all 144 executions in Immediate mode and all 144 in Deferred mode. To reproduce these checks, use a temporary copy of each test project. Change the ReplicatedStorage Interfacer path to point at dist/Interfacer.rbxm relative to the project file. Set Workspace.SignalBehavior in each Rojo project to Immediate, then Deferred, and run the Play suites in each configuration.

Further manual coverage includes late joins and disconnects, physical gamepad and touch input, and sustained frame-time profiling. The gamepad dismissal test injects a button action. Both HiddenIdle cases use real CanvasPosition changes with no hidden reconciliations.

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
