#!/usr/bin/env python3
"""Exhaust both frozen TLC configurations and check source-bound integer contracts."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SPECS = ROOT / "specs/tla"
SMT = ROOT / "verification/ktrade_invariants.smt2"
BINDINGS = ROOT / "verification/reviewed_sha256.json"
LOGS = ROOT / "build/formal"
JAR = Path(os.environ.get("TLA2TOOLS_JAR", "~/.cache/model-check-design/tla2tools-1.8.0.jar")).expanduser().resolve()
JAR_HASH = "b6cd3c359d6b9f5ee8af6699fb8e0e87606cbbff644954fbe79fd8f4b68da6f7"
CONFIGS = {"KTradeSync": (4, 2, 2, 960), "KTradeSyncLarge": (5, 3, 3, 8000)}

# Pair implementation expressions with the corresponding SMT terms. Also
# pin whole files, so changes to surrounding control flow invalidate a proof.
BARS = "src/data/bar_store.k"
OHLCV = "src/core/model/ohlcv.k"
PROVIDERS = "src/data/live_providers.k"
STREAM = "src/data/ws_stream.k"
HISTORY = "src/core/drawings/drawings.k"
REPLAY = "src/core/replay/replay.k"
SCRIPT = "src/core/scripting/engine.k"
WMA = "src/core/indicators/math_ops.k"
WORKSPACE = "src/ui/workspace_state.k"
OVERLAYS = "src/ui/overlays.k"
SOURCES = [
    ([(BARS, "let mid = lo + (hi - lo) / 2;", "lo = mid + 1;", "hi = mid;")],
     ["(+ lo (div (- hi lo) 2))", "(- hi (+ mid 1))", "(- mid lo)"]),
    ([(OHLCV, "struct OHLCV {\n    time:   i64 = 0,"),
      (BARS, "incoming[i].time <= incoming[i - 1].time", "tmp.bars[keep].time < first_t",
       "for i in 0..keep { merged.push(tmp.bars[i]); }"),
      (WORKSPACE, "kt_data::bar_store_prepend(store, older[..])")],
     ["(< older_prev older_last)", "(< older_last first_t)", "(< first_t next_t)"]),
    ([(PROVIDERS, "b.time > 0 && b.low > 0.0 && b.high < 1e300"),
      (STREAM, "if bar_out.time >= st.last_bar_ms {", "if !valid_candle(b) { return false; }"),
      (REPLAY, "clamp(r.cut_bar_idx + 1, 1, all_bars.len)"),
      (WORKSPACE, "kt_replay::replay_visible_slice(app.replay, raw_all)",
       "if bar.time < last_t { return false; }", "app.replay.total_bars = app.cells[ci].bars_len;")],
     ["(< (+ cut_idx 1) total_bars)", "(< (+ cut_idx 1) (+ total_bars live_added))"]),
    ([(SCRIPT, "equity = max(1.0, equity + pnl);", "if equity > peak_eq { peak_eq = equity; }",
       "((peak_eq - equity) / peak_eq) * 100.0", "if dd > max_dd { max_dd = dd; }",
       "if pnl >= 0.0 { wins += 1;", "losses += 1;")],
     ["(ite (< (+ eq pnl) 1) 1 (+ eq pnl))", "(ite (> next_eq pk) next_eq pk)",
      "(div (* (- next_pk next_eq) 10000) next_pk)", "(ite (> dd_bp max_dd) dd_bp max_dd)",
      "(ite (>= pnl 0) (+ wins 1) wins)", "(ite (< pnl 0) (+ losses 1) losses)"]),
    ([(HISTORY, "const MAX_HISTORY_STEPS:   i64 = 32;", "if stack.len >= MAX_HISTORY_STEPS {",
       "stack.resize(MAX_HISTORY_STEPS - 1);", "stack.push(DrawingSnapshot",
       "st.redo_stack.clear();", "pop_history(st.undo_stack,", "pop_history(st.redo_stack,")],
     ["(ite (< u 32) (+ u 1) 32)", "(ite (< r 32) (+ r 1) 32)", "(ite (= op 0) 0",
      "(ite (> u 0) (- u 1) 0)", "(ite (> r 0) (- r 1) 0)"]),
    ([(OVERLAYS, "clamp(app.flyout_y - 16.0, kt_theme::TOPBAR_H + 6.0,",
       "clamp(app.ctx_menu_x, 12.0, max(12.0, win_w - w - 12.0))",
       "clamp(app.ctx_menu_y, 44.0, max(44.0, win_h - h - 44.0))")],
     ["(- vmax len)", "(ite (< raw vmin) vmin (ite (> raw hi) hi raw))"]),
    ([(SCRIPT, "p < 1.0 || p > 2147483647.0 || floor(p) != p", "return p as i64, true;",
       "apply_ta_unary_in_place(fname, per, pool, s_off, n)"),
      (WMA, "let denom = ((p * (p + 1)) as f64) * 0.5;")],
     ["(and (<= 1 period) (<= period 2147483647))", "(* period (+ period 1))"]),
    ([(WORKSPACE, "let end = start + old;", "let delta = count - old;",
       "bars.resize(size + delta,", "let src = size - 1 - k;", "bars[src + delta] = bars[src];",
       "for src in end..size", "cells[i].bars_start += delta;", "cells[i].disp_start += delta;")],
     ["(+ start old)", "(- count old)", "(+ src delta)", "(+ size delta)"]),
]

# Each mutation changes only the indicated theorem. Its counterexample
# must be a model for that theorem, and all remaining checks stay unsat.
MUTATIONS = [
    [("last_index", "(+ lo (div (- hi lo) 2))", "(+ lo (- hi lo))"),
     ("missing_offset", "(+ lo (div (- hi lo) 2))", "(div (- hi lo) 2)"),
     ("underflow", "(+ lo (div (- hi lo) 2))", "(- lo 1)")],
    [("duplicate_join", "(assert (< older_last first_t))", "(assert (<= older_last first_t))"),
     ("duplicate_prefix", "(assert (< older_prev older_last))", "(assert (<= older_prev older_last))"),
     ("reversed_tail", "(assert (< first_t next_t))", "(assert (> first_t next_t))")],
    [("leak_tail", "(ite (< (+ cut_idx 1) (+ total_bars live_added)) (+ cut_idx 1) (+ total_bars live_added))",
       "(+ total_bars live_added)"),
     ("expose_next", "(+ cut_idx 1) (+ total_bars live_added)))", "(+ cut_idx 2) (+ total_bars live_added)))"),
     ("exclude_cut", "(+ cut_idx 1) (+ total_bars live_added)))", "cut_idx (+ total_bars live_added)))")],
    [("no_equity_floor", "(ite (< (+ eq pnl) 1) 1 (+ eq pnl))", "(+ eq pnl)"),
     ("stale_peak", "(ite (> next_eq pk) next_eq pk)", "pk"),
     ("uncounted_flat", "(ite (>= pnl 0)", "(ite (> pnl 0)")],
    [("uncapped_push", "(ite (= op 0) (ite (< u 32) (+ u 1) 32)", "(ite (= op 0) (+ u 1)"),
     ("preserve_redo", "(ite (= op 0) 0", "(ite (= op 0) r"),
     ("double_pop", "(ite (> r 0) (- r 1) 0)", "(ite (> r 0) (- r 2) 0)")],
    [("no_upper", "(ite (> raw hi) hi raw)", "raw"),
     ("no_lower", "(ite (< raw vmin) vmin", "(ite (< raw vmin) raw"),
     ("missing_width", "(- vmax len)", "vmax")],
    [("zero_period", "(<= 1 period)", "(<= 0 period)"),
     ("oversized_period", "(<= period 2147483647)", "(<= period 4294967295)"),
     ("wrong_weight", "(* period (+ period 1))", "(* period (- period 1))")],
    [("reversed_delta", "(- count old)", "(- old count)"),
     ("one_past", "(+ src delta)", "(+ src delta 1)"),
     ("short_buffer", "(+ size delta)", "(+ size delta (- 1))")],
]

TLC_MUTATIONS = {
    "TypeOK": (r"UNCHANGED <<bars, replayCut, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>",
               "replayCut' \\in {replayCut, Len(bars)}\n    /\\ UNCHANGED <<bars, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>"),
    "MonotonicBars": ("bars[Len(bars)] + 1", "bars[Len(bars)]"),
    "NoLookaheadInReplay": ("ComputeVisible(replayActive, Len(newBars), replayCut)", "Len(newBars)"),
    "AtomicPersistenceValid": ("stagingVer' = 0\n    /\\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, diskVer, diskCorrupt, undoLen, redoLen>>",
                               "stagingVer' = 0\n    /\\ diskCorrupt' = TRUE\n    /\\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, diskVer, undoLen, redoLen>>"),
    "UndoRedoBounded": (r"/\ undoLen < MaxHist", r"/\ undoLen <= MaxHist"),
    "HistoryConserved": ("redoLen' = 0", "redoLen' = redoLen"),
    "PersistenceProgress": (r"/\ diskVer < memVer", r"/\ diskVer <= memVer"),
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def mutate(source, old, new):
    require(source.count(old) == 1 and old != new, f"Missing or ambiguous mutation anchor {old!r}")
    return source.replace(old, new)


def check_bindings():
    reviewed = json.loads(BINDINGS.read_text())
    paths = {path for anchors, _ in SOURCES for path, *_ in anchors}
    paths.update({"src/core/storage/persistence.k", "src/ui/app_controller.k",
                  "verification/ktrade_invariants.smt2", "specs/tla/KTradeSync.tla",
                  "specs/tla/KTradeSync.frozen"})
    require(paths == set(reviewed), "Incomplete source bindings")
    for path in sorted(paths):
        require(digest(ROOT / path) == reviewed[path], f"Proof review required for changed source {path}")
    blocks = SMT.read_text().split("(push)")
    require(len(blocks) - 1 == len(SOURCES) == len(MUTATIONS) == 8, "Theorem coverage changed")
    for i, (anchors, clauses) in enumerate(SOURCES, 1):
        for path, *expressions in anchors:
            source = (ROOT / path).read_text()
            for expression in expressions:
                require(expression in source, f"T{i} K source anchor missing in {path}: {expression}")
        for clause in clauses:
            require(clause in blocks[i], f"T{i} SMT clause missing: {clause}")
    print(f"[PASS] {len(SOURCES)} K/SMT bindings and {len(paths)} reviewed files", flush=True)
    return blocks


def solve(label, smt, target=0):
    res = subprocess.run(["z3", "-in"], input=smt, capture_output=True, text=True, timeout=60)
    (LOGS / f"{label}.log").write_text(res.stdout + res.stderr)
    expected = ["unsat"] * len(SOURCES)
    if target:
        expected[target - 1] = "sat"
    statuses = re.findall(r"^(?:sat|unsat|unknown)$", res.stdout, re.M)
    require(res.returncode == 0 and not res.stderr and "(error" not in res.stdout and statuses == expected,
            f"{label} expected {expected}, got {res.stdout} {res.stderr}")
    if target:
        require("(define-fun " in res.stdout, f"{label} missing SAT witness")
    else:
        require(res.stdout.split() == expected, "Unexpected Z3 output")


def run_z3(blocks):
    solve("baseline", "(push)".join(blocks))
    for index, mutations in enumerate(MUTATIONS, 1):
        require(len(mutations) == 3 and len({new for _, _, new in mutations}) == 3, f"T{index} mutant coverage")
        for name, old, new in mutations:
            candidate = blocks.copy()
            changed = mutate(candidate[index], old, new)
            candidate[index] = mutate(changed, "(check-sat)", "(check-sat)\n(get-model)")
            solve(f"T{index}-{name}", "(push)".join(candidate), index)
        print(f"[PASS] Z3 T{index} unsat and {len(mutations)} distinct sat counterexamples", flush=True)


def run_tlc(java, model, config, label, target, baseline):
    safety = target and target != "PersistenceProgress"
    if target:
        model = mutate(model, *TLC_MUTATIONS[target])
    if safety:
        # TypeOK includes the stack limits. Keep all checks active and let
        # TLC report the targeted condition first when multiple checks fail.
        config = mutate(config, f"    {target}\n", "")
        config = mutate(config, "INVARIANTS\n", f"INVARIANTS\n    {target}\n")
    log = LOGS / f"{label}-{target or 'positive'}.log"
    with tempfile.TemporaryDirectory(prefix="ktrade-tlc-") as td:
        (Path(td) / "KTradeSync.tla").write_text(model)
        (Path(td) / "case.cfg").write_text(config)
        cmd = [java, "-Xmx256m", "-XX:ActiveProcessorCount=1", "-XX:+UseParallelGC", "-XX:ParallelGCThreads=1", "-cp", str(JAR), "tlc2.TLC", "-workers", "1"]
        # Defer temporal analysis until breadth-first exploration finishes.
        # Otherwise a periodic check can report a real cycle in a partial graph.
        cmd.extend(["-lncheck", "final"])
        if safety:
            cmd.append("-continue")
        with log.open("w") as stream:
            res = subprocess.run(cmd + ["-config", "case.cfg", "KTradeSync.tla"], cwd=td, stdout=stream,
                                 stderr=subprocess.STDOUT, timeout=300)
    out = log.read_text()
    summaries = re.findall(r"^(\d+) states generated, (\d+) distinct states found, 0 states left on queue\.$", out, re.M)
    require(len(summaries) == 1 and "Finished checking temporal properties" in out and "Exception" not in out,
            f"TLC did not finish exhaustive and temporal checks, see {log}")
    generated, distinct = map(int, summaries[0])
    require(distinct >= baseline, f"Unexpectedly smaller state space, see {log}")
    require(f"Checking temporal properties for the complete state space with {distinct} total distinct states" in out,
            f"Temporal check did not cover the complete graph, see {log}")
    errors = set(re.findall(r"^Error: .+$", out, re.M))
    if not target:
        require(not errors and res.returncode == 0 and distinct == baseline and
                "Model checking completed. No error has been found." in out, f"Positive model failed, see {log}")
    elif safety:
        violation = f"Error: Invariant {target} is violated."
        trace = "Error: The behavior up to this point is:"
        allowed = {violation, trace}
        if target == "UndoRedoBounded":
            allowed.add("Error: Invariant HistoryConserved is violated.")
        require(res.returncode == 0 and {violation, trace} <= errors <= allowed and
                "State 1: <Initial predicate>" in out, f"Wrong safety counterexample, see {log}")
    else:
        require(res.returncode == 13 and errors == {
            f"Error: Temporal property {target} was violated.",
            "Error: The following behavior constitutes a counter-example:",
        } and "State 1: <Initial predicate>" in out and re.search(r"Back to state|Stuttering", out),
                f"Wrong liveness counterexample (status {res.returncode}), see {log}")
    print(f"[PASS] TLC {label} {target or 'positive'}: {generated} generated, {distinct} distinct, "
          "0 states left on queue", flush=True)


def main():
    LOGS.mkdir(parents=True, exist_ok=True)
    reviewed = digest(BINDINGS)
    configs = {name: (SPECS / f"{name}.cfg").read_text() for name in CONFIGS}
    run_z3(check_bindings())
    require(digest(JAR) == JAR_HASH, f"Unexpected TLC jar digest: {JAR}")
    java = os.environ.get("JAVA") or next((p for p in ("/opt/homebrew/opt/openjdk@21/bin/java",
                                                      "/opt/homebrew/opt/java/bin/java", shutil.which("java"))
                                          if p and Path(p).is_file()), None)
    require(java, "Set JAVA to a JDK 21 java executable")
    model = (SPECS / "KTradeSync.tla").read_text()
    for label, (*bounds, baseline) in CONFIGS.items():
        config = configs[label]
        expected = ["SPECIFICATION Spec", "CONSTANTS"]
        expected.extend(f"{key} = {val}" for key, val in zip(("MaxBars", "MaxHist", "MaxDiskVer"), bounds))
        expected += ["INVARIANTS", *list(TLC_MUTATIONS)[:-1], "PROPERTY PersistenceProgress"]
        require([ln.strip() for ln in config.splitlines() if ln.strip()] == expected, f"Config drift in {label}")
        for target in [None, *TLC_MUTATIONS]:
            run_tlc(java, model, config, label, target, baseline)
    require(reviewed == digest(BINDINGS), "Reviewed source list changed during verification")
    for label, initial in configs.items():
        require(initial == (SPECS / f"{label}.cfg").read_text(), f"{label} changed during verification")
    check_bindings()  # Detect concurrent edits during an exhaustive run.
    print("[PASS] 8 Z3 proofs, 24 SAT witnesses, 2 complete TLC graphs, 14 TLC counterexamples")


if __name__ == "__main__":
    main()
