# KTrade verification

Run `make verify` with Python 3.9+, Z3 on `PATH` and Java 21. Set `JAVA` to the
Java executable if needed. The gate accepts the
[TLC 1.8.0 release jar](https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar)
at `~/.cache/model-check-design/tla2tools-1.8.0.jar` or `TLA2TOOLS_JAR`. Its
SHA-256 must be `b6cd3c359d6b9f5ee8af6699fb8e0e87606cbbff644954fbe79fd8f4b68da6f7`.
The CI workflow downloads the same artifact and checks it before use.
The single-worker run uses a 256 MiB heap. TLC 1.8.0 identifies the
violated temporal property by name. The older 1.7.4 process failed during
trace generation for the large history mutant with the same single worker.

## Integer contracts

| Contract | Concrete K operation | Mathematical scope |
| --- | --- | --- |
| T1 | `bar_store_lower_bound` | Midpoint progress for nonempty ranges with up to one billion bars |
| T2 | `bar_store_set` and `bar_store_prepend` | Strict timestamp order across a sorted prefix and its join |
| T3 | `replay_visible_slice` and `ws_apply_live_kline` | A fixed valid replay cutoff isolates the visible length from appends |
| T4 | `run_strategy_backtest` | One accounting step in integer units and basis points |
| T5 | `push_history`, undo and redo | Bounded stacks, branch clearing and preservation of the combined limit |
| T6 | Drawing flyout and context menu placement | A box that fits remains inside its integer viewport |
| T7 | `eval_period` and `ta_wma` | Multiplication in the WMA denominator fits signed 64-bit arithmetic |
| T8 | `resize_bar_slot` | Rebased suffix indices remain packed and move away from unread elements |

`run_formal.py` pairs each theorem with the relevant implementation expressions
and SMT clauses. `reviewed_sha256.json` binds the complete files, including
surrounding control flow. Source edits invalidate the gate before solving.
Review every affected expression, assumption, assertion and mutant, then
update only the reviewed file digests. Never refresh them automatically in CI.

The positive solver output must have eight `unsat` lines. Each of the 24
mutations changes one contract and must produce a model for exactly that
contract while the other seven remain `unsat`. The SMT checks cover integer
abstractions. Floating-point rounding, allocation failure, rendering and
network behavior also require executable tests.

## Interleaving model

`KTradeSync.tla` checks timestamp ordering, cutoff isolation, staged persistence
and drawing history. Both original size configurations remain active.

| Model | MaxBars | MaxHist | MaxDiskVer | Distinct positive states |
| --- | ---: | ---: | ---: | ---: |
| KTradeSync | 4 | 2 | 2 | 960 |
| KTradeSyncLarge | 5 | 3 | 3 | 8,000 |

`Spec` permits all interleavings. `PersistenceProgress` assumes weak fairness
of the combined completion actions and checks eventual exit from staging.
A failed write may leave the prior version on disk. Staging requires a newer
in-memory revision, so every staged positive state has `stagingVer > diskVer`.

Each configuration runs one positive graph and seven independent mutations.
The liveness mutant admits staging an already committed revision. The safety
mutants cover invalid cutoff indexing, duplicate timestamps, replay leakage,
corrupt publication, over-capacity pushes and retained redo entries after
a branch. All safety checks remain enabled. When an oversized push also
exceeds the combined bound, TLC must still identify `UndoRedoBounded`.

TLC uses `-lncheck final` to run temporal checks over the completed graph and `-continue` for safety counterexamples to exhaust the queue. Its
success exit code alone cannot establish a positive result. Each negative
run needs the expected diagnostic and an initial-state trace. The temporal
case also requires a cycle or stutter. Every run must report completed
temporal checks and `0 states left on queue`. Logs and SAT models are under
`build/formal/`.

The model abstracts a single writer and atomic rename. It does not establish
durability through power loss or resolve concurrent edits from independent
desktop sessions. `make workspace-e2e` terminates an actual writer during a
series of commits, reopens the file in a new process, saves another revision
and checks a second restart. The signal is asynchronous and may land between
writes.
