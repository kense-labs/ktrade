--------------------- MODULE KTradePaperOMS ---------------------
\* Models KTrade's P3 Local Paper & Bar-Replay Execution OMS (`kt_core/execution/paper_oms.k`):
\*   - Exact cash + locked margin + fees conservation (`oms_can_lock_margin` / `oms_cash_after_lock`)
\*   - Bracket entry creating mutually exclusive OCO SL & TP orders (`oms_oco_sibling_should_cancel`)
\*   - Circuit-breaker risk gate blocking new exposure while allowing risk-reducing exits
\*   - Zero-lookahead Bar Replay fill cutoff (`oms_replay_bar_allowed`: filled bar <= replayCut)

EXTENDS Naturals

CONSTANTS InitCash, MaxBars

OrderStates == {"None", "Working", "Filled", "Cancelled"}

VARIABLES
    cash,               \* Available cash cents (0..InitCash)
    margin,             \* Locked initial margin cents (0..InitCash)
    totalFees,          \* Cumulative fees paid (0..InitCash)
    posOpen,            \* TRUE iff a position is currently open
    slState,            \* Bracket SL leg status
    tpState,            \* Bracket TP leg status
    cbTripped,          \* TRUE iff daily/drawdown risk circuit breaker tripped
    openedWhileHalted,  \* Ghost safety flag: TRUE only if new exposure opened while cbTripped
    replayActive,       \* TRUE iff Bar Replay mode is active
    replayCut,          \* Current replay cutoff bar index (1..MaxBars)
    lastReplayFillBar   \* Highest bar index matched during active replay (0..MaxBars)

vars == <<cash, margin, totalFees, posOpen, slState, tpState, cbTripped,
          openedWhileHalted, replayActive, replayCut, lastReplayFillBar>>

Init ==
    /\ cash = InitCash
    /\ margin = 0
    /\ totalFees = 0
    /\ posOpen = FALSE
    /\ slState = "None"
    /\ tpState = "None"
    /\ cbTripped = FALSE
    /\ openedWhileHalted = FALSE
    /\ replayActive = FALSE
    /\ replayCut = 1
    /\ lastReplayFillBar = 0

\* Submit a risk-sized Bracket entry when flat and risk circuit breaker is armed (not tripped)
SubmitBracket ==
    /\ ~cbTripped
    /\ ~posOpen
    /\ slState = "None"
    /\ tpState = "None"
    /\ cash >= 2
    /\ \E m \in 1..(cash - 1) :
        /\ cash' = cash - m - 1
        /\ margin' = m
        /\ totalFees' = totalFees + 1
        /\ posOpen' = TRUE
        /\ slState' = "Working"
        /\ tpState' = "Working"
        /\ openedWhileHalted' = IF cbTripped THEN TRUE ELSE openedWhileHalted
        /\ UNCHANGED <<cbTripped, replayActive, replayCut, lastReplayFillBar>>

\* Stop-Loss leg fills on an eligible bar and atomically cancels its OCO TP sibling
FillSL ==
    /\ posOpen
    /\ slState = "Working"
    /\ \E b \in 1..(IF replayActive THEN replayCut ELSE MaxBars) :
        /\ cash' = cash + margin
        /\ margin' = 0
        /\ posOpen' = FALSE
        /\ slState' = "Filled"
        /\ tpState' = IF tpState = "Working" THEN "Cancelled" ELSE tpState
        /\ lastReplayFillBar' = IF replayActive /\ b > lastReplayFillBar THEN b ELSE lastReplayFillBar
        /\ UNCHANGED <<totalFees, cbTripped, openedWhileHalted, replayActive, replayCut>>

\* Take-Profit leg fills on an eligible bar and atomically cancels its OCO SL sibling
FillTP ==
    /\ posOpen
    /\ tpState = "Working"
    /\ \E b \in 1..(IF replayActive THEN replayCut ELSE MaxBars) :
        /\ cash' = cash + margin
        /\ margin' = 0
        /\ posOpen' = FALSE
        /\ tpState' = "Filled"
        /\ slState' = IF slState = "Working" THEN "Cancelled" ELSE slState
        /\ lastReplayFillBar' = IF replayActive /\ b > lastReplayFillBar THEN b ELSE lastReplayFillBar
        /\ UNCHANGED <<totalFees, cbTripped, openedWhileHalted, replayActive, replayCut>>

\* Manual market close (always allowed even if circuit breaker is tripped; cancels working OCO legs)
ManualClose ==
    /\ posOpen
    /\ cash' = cash + margin
    /\ margin' = 0
    /\ posOpen' = FALSE
    /\ slState' = IF slState = "Working" THEN "Cancelled" ELSE slState
    /\ tpState' = IF tpState = "Working" THEN "Cancelled" ELSE tpState
    /\ UNCHANGED <<totalFees, cbTripped, openedWhileHalted, replayActive, replayCut, lastReplayFillBar>>

\* Archive settled OCO legs once position is flat so a new trade cycle can open
ArchiveSettled ==
    /\ ~posOpen
    /\ (slState # "None" \/ tpState # "None")
    /\ slState' = "None"
    /\ tpState' = "None"
    /\ UNCHANGED <<cash, margin, totalFees, posOpen, cbTripped, openedWhileHalted, replayActive, replayCut, lastReplayFillBar>>

\* Risk circuit breaker trips (blocks new SubmitBracket entries)
TripCircuitBreaker ==
    /\ ~cbTripped
    /\ cbTripped' = TRUE
    /\ UNCHANGED <<cash, margin, totalFees, posOpen, slState, tpState, openedWhileHalted, replayActive, replayCut, lastReplayFillBar>>

\* Enter Bar Replay at cutoff bar 1 (resets replay fill watermark)
EnterReplay ==
    /\ ~replayActive
    /\ replayActive' = TRUE
    /\ replayCut' = 1
    /\ lastReplayFillBar' = 0
    /\ UNCHANGED <<cash, margin, totalFees, posOpen, slState, tpState, cbTripped, openedWhileHalted>>

\* Step Bar Replay forward by 1 bar
StepReplayForward ==
    /\ replayActive
    /\ replayCut < MaxBars
    /\ replayCut' = replayCut + 1
    /\ UNCHANGED <<cash, margin, totalFees, posOpen, slState, tpState, cbTripped, openedWhileHalted, replayActive, lastReplayFillBar>>

\* Exit Bar Replay back to live chart
ExitReplay ==
    /\ replayActive
    /\ replayActive' = FALSE
    /\ lastReplayFillBar' = 0
    /\ UNCHANGED <<cash, margin, totalFees, posOpen, slState, tpState, cbTripped, openedWhileHalted, replayCut>>

Next ==
    \/ SubmitBracket
    \/ FillSL
    \/ FillTP
    \/ ManualClose
    \/ ArchiveSettled
    \/ TripCircuitBreaker
    \/ EnterReplay
    \/ StepReplayForward
    \/ ExitReplay

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ cash \in 0..InitCash
    /\ margin \in 0..InitCash
    /\ totalFees \in 0..InitCash
    /\ posOpen \in BOOLEAN
    /\ slState \in OrderStates
    /\ tpState \in OrderStates
    /\ cbTripped \in BOOLEAN
    /\ openedWhileHalted \in BOOLEAN
    /\ replayActive \in BOOLEAN
    /\ replayCut \in 1..MaxBars
    /\ lastReplayFillBar \in 0..MaxBars

CashMarginConserved ==
    /\ cash >= 0
    /\ margin >= 0
    /\ cash + margin + totalFees = InitCash
    /\ (posOpen <=> margin > 0)

OcoMutuallyExclusive ==
    /\ ~(slState = "Filled" /\ tpState = "Filled")
    /\ (slState = "Filled" => tpState # "Working")
    /\ (tpState = "Filled" => slState # "Working")

CircuitBreakerEnforced == ~openedWhileHalted

ReplayNoLookaheadFill == replayActive => (lastReplayFillBar <= replayCut)

=============================================================================
