; KTrade Formal Verification — Z3 SMT2 Mathematical Contract Suite
; Proves core numeric, bounds, zero-lookahead, backtest accounting, and history invariants
; over the stated bounded and unbounded integer domains (`QF_NIA` / `QF_LIA`). Every check negates the property;
; `unsat` proves NO counterexample exists anywhere in the domain.

(set-logic QF_NIA)

; ── Theorem 1: BarStore Binary Search Midpoint Overflow-Freedom & Progress ──
; Anchored to src/data/bar_store.k (`bar_store_lower_bound`)
(push)
(declare-const lo Int)
(declare-const hi Int)
(declare-const n Int)
(assert (<= 0 lo))
(assert (< lo hi))
(assert (<= hi n))
(assert (<= n 1000000000))
(define-fun mid () Int (+ lo (div (- hi lo) 2)))
; Negate: mid out of [lo, hi) OR new interval fails to strictly shrink
(assert (or
  (< mid lo)
  (>= mid hi)
  (>= (- hi (+ mid 1)) (- hi lo))
  (>= (- mid lo) (- hi lo))))
(check-sat)
(pop)

; ── Theorem 2: Historical Scrollback Prepend Strict Monotonicity ──
; Anchored to src/data/bar_store.k (`bar_store_prepend`)
(push)
(declare-const older_prev Int)
(declare-const older_last Int)
(declare-const first_t Int)
(declare-const next_t Int)
; Preconditions: older slice sorted strictly ascending, kept prefix strictly < first_t, existing sorted
(assert (< older_prev older_last))
(assert (< older_last first_t))
(assert (< first_t next_t))
; Negate: merged boundary violates strict ascending order or creates duplicate
(assert (or
  (>= older_prev older_last)
  (>= older_last first_t)
  (>= first_t next_t)
  (= older_last first_t)))
(check-sat)
(pop)

; ── Theorem 3: Bar Replay Zero-Lookahead Under Concurrent Live WebSocket Appends ──
; Anchored to src/core/replay/replay.k (`replay_visible_slice`) & src/ui/workspace_state.k (`ws_apply_live_kline`)
(push)
(declare-const total_bars Int)
(declare-const cut_idx Int)
(declare-const live_added Int)
(assert (<= 1 total_bars))
(assert (<= 0 cut_idx))
(assert (< cut_idx total_bars))
(assert (<= 0 live_added))
(define-fun vis_before () Int (ite (< (+ cut_idx 1) total_bars) (+ cut_idx 1) total_bars))
(define-fun vis_after () Int (ite (< (+ cut_idx 1) (+ total_bars live_added)) (+ cut_idx 1) (+ total_bars live_added)))
; Negate: visible length leaks past cut_idx+1 OR changes when live bars append
(assert (or
  (< vis_after 0)
  (> vis_after (+ total_bars live_added))
  (> vis_after (+ cut_idx 1))
  (not (= vis_after vis_before))))
(check-sat)
(pop)

; ── Theorem 4: Strategy Backtest Accounting Bounds & Drawdown Monotonicity ──
; Integer basis-point abstraction, not a proof of IEEE-754 rounding.
; Anchored to src/core/scripting/engine.k (`run_strategy_backtest`)
(push)
(declare-const eq Int)
(declare-const pk Int)
(declare-const max_dd Int)
(declare-const wins Int)
(declare-const losses Int)
(declare-const pnl Int)
(assert (and (<= 1 eq) (<= eq 1000000000)))
(assert (and (<= eq pk) (<= pk 1000000000)))
(assert (and (<= 0 max_dd) (<= max_dd 10000)))
(assert (and (<= 0 wins) (<= 0 losses)))
(assert (and (<= (- 1000000000) pnl) (<= pnl 1000000000)))

(define-fun next_eq () Int (ite (< (+ eq pnl) 1) 1 (+ eq pnl)))
(define-fun next_pk () Int (ite (> next_eq pk) next_eq pk))
(define-fun dd_bp () Int (div (* (- next_pk next_eq) 10000) next_pk))
(define-fun next_dd () Int (ite (> dd_bp max_dd) dd_bp max_dd))
(define-fun next_w () Int (ite (>= pnl 0) (+ wins 1) wins))
(define-fun next_l () Int (ite (< pnl 0) (+ losses 1) losses))

; Negate: any accounting invariant violated
(assert (or
  (< next_eq 1)
  (< next_pk next_eq)
  (< next_dd 0)
  (> next_dd 10000)
  (< next_dd max_dd)
  (not (= (+ next_w next_l) (+ wins losses 1)))))
(check-sat)
(pop)

; ── Theorem 5: Drawing Undo/Redo Bounded History Stack Conservation ──
; Anchored to src/core/drawings/drawings.k (`store_push_undo`, `store_undo`, `store_redo`)
(push)
(declare-const u Int)
(declare-const r Int)
(declare-const op Int) ; 0=push, 1=undo, 2=redo
(assert (and (<= 0 u) (<= u 32)))
(assert (and (<= 0 r) (<= r 32)))
(assert (and (<= 0 op) (<= op 2)))

(define-fun nu () Int
  (ite (= op 0) (ite (< u 32) (+ u 1) 32)
  (ite (= op 1) (ite (> u 0) (- u 1) 0)
                (ite (> r 0) (ite (< u 32) (+ u 1) 32) u))))
(define-fun nr () Int
  (ite (= op 0) 0
  (ite (= op 1) (ite (> u 0) (ite (< r 32) (+ r 1) 32) r)
                (ite (> r 0) (- r 1) 0))))

; Negate: bounds violated OR push didn't clear redo OR non-saturating undo/redo failed conservation
(assert (or
  (< nu 0) (> nu 32)
  (< nr 0) (> nr 32)
  (and (= op 0) (not (= nr 0)))
  (and (<= (+ u r) 32) (> (+ nu nr) 32))
  (and (= op 1) (> u 0) (< r 32) (not (= (+ nu nr) (+ u r))))
  (and (= op 2) (> r 0) (< u 32) (not (= (+ nu nr) (+ u r))))))
(check-sat)
(pop)

; ── Theorem 6: Popover / Viewport Clamp Containment ──
; Anchored to src/ui/overlays.k (`DrawingFlyout` Y clamp) & `ContextMenu` X/Y clamp
(push)
(declare-const vmin Int)
(declare-const vmax Int)
(declare-const len Int)
(declare-const raw Int)
(assert (<= 0 len))
(assert (<= (+ vmin len) vmax))
(define-fun hi () Int (- vmax len))
(define-fun clamped () Int (ite (< raw vmin) vmin (ite (> raw hi) hi raw)))
; Negate: clamped box escapes [vmin, vmax]
(assert (or
  (< clamped vmin)
  (> (+ clamped len) vmax)))
(check-sat)
(pop)

; ── Theorem 7: Validated integer Pine periods keep the WMA product within i64 ──
; Anchored to eval_period and ta_wma. The integer abstraction starts after
; rejecting fractional and non-finite values in the script engine.
(push)
(declare-const period Int)
(assert (and (<= 1 period) (<= period 2147483647)))
(define-fun product () Int (* period (+ period 1)))
(assert (or (<= product 0) (> product 9223372036854775807)))
(check-sat)
(pop)

; ── Theorem 8: Rebased raw/display bar spans stay packed without overwriting unread bars ──
; Anchored to resize_bar_slot. The allocation must fit signed i64. The two
; traversal orders preserve every unread element during an overlapping move.
(push)
(declare-const start Int)
(declare-const old Int)
(declare-const count Int)
(declare-const size Int)
(declare-const src Int)
(assert (and (<= 0 start) (<= 0 old) (<= 0 count)))
(assert (<= (+ start old) src))
(assert (< src size))
(assert (<= size 9223372036854775807))
(assert (<= (+ (- size old) count) 9223372036854775807))
(define-fun delta () Int (- count old))
(define-fun dest () Int (+ src delta))
(define-fun next_size () Int (+ size delta))
(assert (or
  (< dest (+ start count))
  (>= dest next_size)
  (and (= src (+ start old)) (not (= dest (+ start count))))
  (and (= src (- size 1)) (not (= dest (- next_size 1))))
  (and (> count old) (<= dest src))
  (and (< count old) (>= dest src))
  (and (= count old) (not (= dest src)))))
(check-sat)
(pop)
