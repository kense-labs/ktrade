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
OB_CONFIG = ("KTradeOrderBookSync", 5, 3, 378)
OMS_CONFIG = ("KTradePaperOMS", 4, 3, 396)

# Pair implementation expressions with the corresponding SMT terms. Also
# pin whole files (both local UI and locked kense-labs/ktrade-* packages),
# so changes to surrounding control flow invalidate a proof.
BARS = "pkg:ktrade_core/kt_core/data/bar_store.k"
OHLCV = "pkg:ktrade_core/kt_core/model/ohlcv.k"
PROVIDERS = "pkg:ktrade_data/kt_data/live_providers.k"
STREAM = "pkg:ktrade_data/kt_data/ws_stream.k"
HISTORY = "pkg:ktrade_core/kt_core/drawings/drawings.k"
REPLAY = "pkg:ktrade_core/kt_core/replay/replay.k"
SCRIPT = "pkg:ktrade_core/kt_core/scripting/engine.k"
WMA = "pkg:ktrade_core/kt_core/indicators/math_ops.k"
ORDERBOOK = "pkg:ktrade_core/kt_core/orderflow/orderbook.k"
RISK = "pkg:ktrade_core/kt_core/risk/position_sizer.k"
SIMULATOR = "pkg:ktrade_core/kt_core/backtest/simulator.k"
PAPER_OMS = "pkg:ktrade_core/kt_core/execution/paper_oms.k"
FORMULA = "pkg:ktrade_core/kt_core/model/formula_expr.k"
SCREENER = "pkg:ktrade_core/kt_core/screener/scanner.k"
OPTIONS = "pkg:ktrade_core/kt_core/options/black_scholes.k"
SEASONALITY = "pkg:ktrade_core/kt_core/analytics/seasonality.k"
PERSIST = "pkg:ktrade_data/kt_data/persistence.k"
JOURNAL_STORE = "pkg:ktrade_data/kt_data/journal_store.k"
DERIBIT_OPTIONS = "pkg:ktrade_data/kt_data/deribit_options.k"
FUNDAMENTALS = "pkg:ktrade_data/kt_data/fundamentals.k"
WORKSPACE = "src/ui/workspace_state.k"
OVERLAYS = "src/ui/overlays.k"


def load_locked_pkg_dirs():
    home = Path(os.environ.get("K_HOME", "~/.klang")).expanduser().resolve()
    pkgs = {}
    for line in (ROOT / "k.lock").read_text().splitlines():
        parts = line.split("\t")
        if len(parts) >= 5 and parts[0] == "git":
            name, url, sha = parts[1], parts[2], parts[4]
            repo = url.removeprefix("https://").removesuffix(".git")
            pkgs[name] = home / "pkg" / repo / sha[:12]
    return pkgs


def resolve_bound_path(spec_path, pkg_dirs):
    if spec_path.startswith("pkg:"):
        rest = spec_path[4:]
        pkg, rel = rest.split("/", 1)
        require(pkg in pkg_dirs, f"Missing locked package {pkg} in k.lock")
        return pkg_dirs[pkg] / rel
    return ROOT / spec_path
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

OB_TLC_MUTATIONS = {
    "NeverCrossed": (r"RejectCrossedSnapshot ==\n    /\ ~synced\n    /\ UNCHANGED vars",
                     "RejectCrossedSnapshot ==\n    /\\ ~synced\n    /\\ crossed' = TRUE\n    /\\ UNCHANGED <<synced, lastId, exchangeSeq, bidCount, askCount, seqGaps>>"),
    "SyncedHasValidSeq": (r"lastId' = exchangeSeq", "lastId' = 0"),
    "ResyncEventuallyConverges": (r"Spec == Init /\ [][Next]_vars /\ WF_vars(ApplySnapshot)",
                                  "Spec == Init /\\ [][Next]_vars"),
}

OMS_TLC_MUTATIONS = {
    "CashMarginConserved": ("margin' = m", "margin' = 0"),
    "OcoMutuallyExclusive": (
        'slState\' = "Filled"\n        /\\ tpState\' = IF tpState = "Working" THEN "Cancelled" ELSE tpState',
        'slState\' = "Filled"\n        /\\ tpState\' = tpState',
    ),
    "CircuitBreakerEnforced": ("SubmitBracket ==\n    /\\ ~cbTripped", "SubmitBracket =="),
    "ReplayNoLookaheadFill": (
        'FillSL ==\n    /\\ posOpen\n    /\\ slState = "Working"\n    /\\ \\E b \\in 1..(IF replayActive THEN replayCut ELSE MaxBars) :',
        'FillSL ==\n    /\\ posOpen\n    /\\ slState = "Working"\n    /\\ \\E b \\in 1..MaxBars :',
    ),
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
    pkg_dirs = load_locked_pkg_dirs()
    reviewed = json.loads(BINDINGS.read_text())
    paths = {path for anchors, _ in SOURCES for path, *_ in anchors}
    paths.update({PERSIST, JOURNAL_STORE, DERIBIT_OPTIONS, FUNDAMENTALS,
                  ORDERBOOK, RISK, SIMULATOR, PAPER_OMS, FORMULA, SCREENER, OPTIONS, SEASONALITY,
                  "src/ui/app_controller.k",
                  "verification/ktrade_invariants.smt2", "specs/tla/KTradeSync.tla",
                  "specs/tla/KTradeSync.frozen", "specs/tla/KTradeOrderBookSync.tla",
                  "specs/tla/KTradePaperOMS.tla"})
    require(paths == set(reviewed), f"Incomplete source bindings: {paths ^ set(reviewed)}")
    for path in sorted(paths):
        resolved = resolve_bound_path(path, pkg_dirs)
        require(resolved.is_file(), f"Missing bound source file {resolved}")
        require(digest(resolved) == reviewed[path], f"Proof review required for changed source {path}")
    blocks = SMT.read_text().split("(push)")
    require(len(blocks) - 1 == len(SOURCES) == len(MUTATIONS) == 8, "Theorem coverage changed")
    for i, (anchors, clauses) in enumerate(SOURCES, 1):
        for path, *expressions in anchors:
            source = resolve_bound_path(path, pkg_dirs).read_text()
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


def run_ob_tlc(java):
    label, max_seq, max_lv, baseline = OB_CONFIG
    model = (SPECS / f"{label}.tla").read_text()
    config = (SPECS / f"{label}.cfg").read_text()
    for target in [None, *OB_TLC_MUTATIONS]:
        safety = target and target != "ResyncEventuallyConverges"
        cand_model = model
        if target:
            old, new = OB_TLC_MUTATIONS[target]
            old = old.replace(r"\n", "\n")
            cand_model = mutate(cand_model, old, new)
        log = LOGS / f"{label}-{target or 'positive'}.log"
        with tempfile.TemporaryDirectory(prefix="ktrade-ob-tlc-") as td:
            (Path(td) / f"{label}.tla").write_text(cand_model)
            (Path(td) / "case.cfg").write_text(config)
            cmd = [java, "-Xmx256m", "-XX:ActiveProcessorCount=1", "-XX:+UseParallelGC",
                   "-XX:ParallelGCThreads=1", "-cp", str(JAR), "tlc2.TLC", "-workers", "1", "-lncheck", "final"]
            if safety:
                cmd.append("-continue")
            with log.open("w") as stream:
                res = subprocess.run(cmd + ["-config", "case.cfg", f"{label}.tla"], cwd=td,
                                     stdout=stream, stderr=subprocess.STDOUT, timeout=180)
        out = log.read_text()
        summaries = re.findall(r"^(\d+) states generated, (\d+) distinct states found, 0 states left on queue\.$", out, re.M)
        require(len(summaries) == 1 and "Exception" not in out, f"OB TLC incomplete, see {log}")
        generated, distinct = map(int, summaries[0])
        if not target:
            require(res.returncode == 0 and distinct == baseline and
                    "Model checking completed. No error has been found." in out, f"OB positive failed, see {log}")
        elif safety:
            require(f"Error: Invariant {target} is violated." in out, f"OB safety mutant {target} missed, see {log}")
        else:
            require(res.returncode == 13 and f"Error: Temporal property {target} was violated." in out,
                    f"OB liveness mutant {target} missed, see {log}")
        print(f"[PASS] TLC {label} {target or 'positive'}: {generated} generated, {distinct} distinct, 0 states left on queue", flush=True)


def run_oms_tlc(java):
    label, init_cash, max_bars, baseline = OMS_CONFIG
    model = (SPECS / f"{label}.tla").read_text()
    config = (SPECS / f"{label}.cfg").read_text()
    for target in [None, *OMS_TLC_MUTATIONS]:
        cand_model = model
        cand_cfg = config
        if target:
            old, new = OMS_TLC_MUTATIONS[target]
            old = old.replace(r"\n", "\n")
            cand_model = mutate(cand_model, old, new)
            cand_cfg = mutate(cand_cfg, f"    {target}\n", "")
            cand_cfg = mutate(cand_cfg, "INVARIANTS\n", f"INVARIANTS\n    {target}\n")
        log = LOGS / f"{label}-{target or 'positive'}.log"
        with tempfile.TemporaryDirectory(prefix="ktrade-oms-tlc-") as td:
            (Path(td) / f"{label}.tla").write_text(cand_model)
            (Path(td) / "case.cfg").write_text(cand_cfg)
            cmd = [java, "-Xmx256m", "-XX:ActiveProcessorCount=1", "-XX:+UseParallelGC",
                   "-XX:ParallelGCThreads=1", "-cp", str(JAR), "tlc2.TLC", "-workers", "1"]
            if target:
                cmd.append("-continue")
            with log.open("w") as stream:
                res = subprocess.run(cmd + ["-config", "case.cfg", f"{label}.tla"], cwd=td,
                                     stdout=stream, stderr=subprocess.STDOUT, timeout=180)
        out = log.read_text()
        summaries = re.findall(r"^(\d+) states generated, (\d+) distinct states found, 0 states left on queue\.$", out, re.M)
        require(len(summaries) == 1 and "Exception" not in out, f"OMS TLC incomplete, see {log}")
        generated, distinct = map(int, summaries[0])
        if not target:
            require(res.returncode == 0 and distinct == baseline and
                    "Model checking completed. No error has been found." in out, f"OMS positive failed, see {log}")
        else:
            require(f"Error: Invariant {target} is violated." in out, f"OMS safety mutant {target} missed, see {log}")
        print(f"[PASS] TLC {label} {target or 'positive'}: {generated} generated, {distinct} distinct, 0 states left on queue", flush=True)


def run_k_native_verify():
    env = os.environ.copy()
    env["PATH"] = f"/opt/homebrew/bin:/usr/local/bin:{Path.home()}/.local/bin:{env.get('PATH', '')}"
    res = subprocess.run(["k", "verify", "--offline", "--locked", "main.k", "--solver", "builtin", "--stats"],
                         cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)
    out = res.stdout + res.stderr
    (LOGS / "k-native-verify.log").write_text(out)
    require(res.returncode == 0, f"k verify failed (rc={res.returncode}), see {LOGS / 'k-native-verify.log'}")
    m_stats = re.search(r"stats:\s+functions=(\d+)\s+obligations=(\d+)\s+solver=builtin", out)
    m_sum = re.search(r"summary:\s+compiler_proved=(\d+)\s+smt_verified=(\d+).*?counterexamples=(\d+)\s+vacuous=(\d+)\s+weak_spec=(\d+)\s+unknown=(\d+)\s+failed=(\d+)", out)
    require(m_stats and m_sum, f"Missing k verify stats/summary, see {LOGS / 'k-native-verify.log'}")
    obls = int(m_stats.group(2))
    proved = int(m_sum.group(1)) + int(m_sum.group(2))
    ce, vac, weak, unk, fail = (int(m_sum.group(i)) for i in range(3, 8))
    require(obls >= 30 and proved == obls and ce == 0 and vac == 0 and weak == 0 and unk == 0 and fail == 0,
            f"k verify fail-closed gate violated: obls={obls} proved={proved} ce={ce} vac={vac} weak={weak} unk={unk} fail={fail}")
    print(f"[PASS] k verify (builtin): {proved}/{obls} obligations proved, 0 counterexamples, 0 unknown", flush=True)


def main():
    LOGS.mkdir(parents=True, exist_ok=True)
    reviewed = digest(BINDINGS)
    configs = {name: (SPECS / f"{name}.cfg").read_text() for name in CONFIGS}
    run_z3(check_bindings())
    run_k_native_verify()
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
    run_ob_tlc(java)
    run_oms_tlc(java)
    require(reviewed == digest(BINDINGS), "Reviewed source list changed during verification")
    for label, initial in configs.items():
        require(initial == (SPECS / f"{label}.cfg").read_text(), f"{label} changed during verification")
    check_bindings()  # Detect concurrent edits during an exhaustive run.
    print("[PASS] 8 Z3 proofs, 24 SAT witnesses, k verify builtin, 4 complete TLC graphs, 21 TLC counterexamples")


if __name__ == "__main__":
    main()
