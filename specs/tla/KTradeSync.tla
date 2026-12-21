------------------------- MODULE KTradeSync -------------------------
\* sync: 7f6b37c
\* Models the concurrent/interleaved state machine of KTrade's:
\*   1. Live WebSocket Kline Stream (tail update, new bar append, stale drop)
\*   2. Left-Edge Historical Scrollback Prepend
\*   3. Bar Replay Zero-Lookahead Isolation
\*   4. Atomic Workspace Persistence (temp stage + atomic rename + mid-write crash)
\*   5. Bounded Drawing Undo/Redo Stack
\*
\* anchor bars: src/ui/workspace_state.k:226@7f6b37c
\* anchor replayActive: src/core/replay/replay.k:12@7f6b37c
\* anchor replayCut: src/core/replay/replay.k:15@7f6b37c
\* anchor visibleLen: src/core/replay/replay.k:73@7f6b37c
\* anchor memVer: src/ui/workspace_state.k:263@7f6b37c
\* anchor stagingVer: src/core/storage/persistence.k:297@7f6b37c
\* anchor diskVer: src/core/storage/persistence.k:297@7f6b37c
\* anchor diskCorrupt: model-only — tracks whether a mid-write crash corrupted the committed file
\* anchor undoLen: src/core/drawings/drawings.k:84@7f6b37c
\* anchor redoLen: src/core/drawings/drawings.k:85@7f6b37c

EXTENDS Naturals, Sequences

CONSTANTS MaxBars, MaxHist, MaxDiskVer

VARIABLES
    bars,          \* Sequence of strictly increasing integer timestamps
    replayActive,  \* Boolean: Bar Replay active
    replayCut,     \* 0-based cutoff bar index (0 .. Len(bars)-1)
    visibleLen,    \* Number of bars exposed to chart/indicators
    memVer,        \* In-memory workspace revision (1..MaxDiskVer)
    stagingVer,    \* 0 = idle, >0 = version being written to temp file before atomic rename
    diskVer,       \* Last atomically committed workspace version on disk
    diskCorrupt,   \* TRUE only if a non-atomic write crashed mid-flight (must stay FALSE)
    undoLen,       \* Drawing undo stack depth (0..MaxHist)
    redoLen        \* Drawing redo stack depth (0..MaxHist)

vars == <<bars, replayActive, replayCut, visibleLen, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

Min2(a, b) == IF a < b THEN a ELSE b

ComputeVisible(act, len, cut) ==
    IF len = 0 THEN 0
    ELSE IF ~act THEN len
    ELSE Min2(cut + 1, len)

Init ==
    /\ bars = <<10, 11>>
    /\ replayActive = FALSE
    /\ replayCut = 1
    /\ visibleLen = 2
    /\ memVer = 1
    /\ stagingVer = 0
    /\ diskVer = 1
    /\ diskCorrupt = FALSE
    /\ undoLen = 0
    /\ redoLen = 0

\* 1. Live WebSocket Kline: append strictly newer bar (or update tail) while preserving Replay isolation
\* anchor WsAppendBar: src/ui/workspace_state.k:750-776@7f6b37c
WsAppendBar ==
    /\ Len(bars) < MaxBars
    /\ LET nextT == bars[Len(bars)] + 1
           newBars == Append(bars, nextT)
       IN /\ bars' = newBars
          /\ visibleLen' = ComputeVisible(replayActive, Len(newBars), replayCut)
          /\ UNCHANGED <<replayActive, replayCut, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* 2. Live WebSocket Kline: stale timestamp strictly older than tail is rejected (no-op)
\* anchor WsRejectStale: src/ui/workspace_state.k:756@7f6b37c
WsRejectStale ==
    /\ Len(bars) >= 2
    /\ UNCHANGED vars

\* 3. Left-Edge Historical Scrollback: prepend strictly older bar (adjusts replayCut by +1 to keep exact bar)
\* anchor ScrollbackPrepend: src/ui/workspace_state.k:691-745@7f6b37c
ScrollbackPrepend ==
    /\ Len(bars) < MaxBars
    /\ bars[1] > 1
    /\ LET olderT == bars[1] - 1
           newBars == <<olderT>> \o bars
           newCut == IF replayActive THEN replayCut + 1 ELSE replayCut
       IN /\ bars' = newBars
          /\ replayCut' = newCut
          /\ visibleLen' = ComputeVisible(replayActive, Len(newBars), newCut)
          /\ UNCHANGED <<replayActive, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* 4. Bar Replay Enter / Step Forward / Step Back / Exit
\* anchor ReplayEnter: src/core/replay/replay.k:22-30@7f6b37c
ReplayEnter ==
    /\ ~replayActive
    /\ Len(bars) >= 2
    /\ replayActive' = TRUE
    /\ replayCut' = 0
    /\ visibleLen' = ComputeVisible(TRUE, Len(bars), 0)
    /\ UNCHANGED <<bars, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* anchor ReplayStepForward: src/core/replay/replay.k:37-44@7f6b37c
ReplayStepForward ==
    /\ replayActive
    /\ replayCut + 1 < Len(bars)
    /\ replayCut' = replayCut + 1
    /\ visibleLen' = ComputeVisible(TRUE, Len(bars), replayCut + 1)
    /\ UNCHANGED <<bars, replayActive, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* anchor ReplayStepBack: src/core/replay/replay.k:47-53@7f6b37c
ReplayStepBack ==
    /\ replayActive
    /\ replayCut > 0
    /\ replayCut' = replayCut - 1
    /\ visibleLen' = ComputeVisible(TRUE, Len(bars), replayCut - 1)
    /\ UNCHANGED <<bars, replayActive, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* anchor ReplayExit: src/core/replay/replay.k:32-35@7f6b37c
ReplayExit ==
    /\ replayActive
    /\ replayActive' = FALSE
    /\ visibleLen' = Len(bars)
    /\ UNCHANGED <<bars, replayCut, memVer, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* 5. Atomic Workspace Persistence: mutate in-memory -> stage temp file -> atomic rename OR mid-stage crash
\* anchor PersistMutate: src/ui/app_controller.k:867@7f6b37c
PersistMutate ==
    /\ memVer < MaxDiskVer
    /\ memVer' = memVer + 1
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, stagingVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* anchor PersistStageTemp: src/core/storage/persistence.k:297@7f6b37c
PersistStageTemp ==
    /\ stagingVer = 0
    /\ diskVer < memVer
    /\ stagingVer' = memVer
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* anchor PersistAtomicRename: src/core/storage/persistence.k:297@7f6b37c
PersistAtomicRename ==
    /\ stagingVer > 0
    /\ diskVer' = stagingVer
    /\ stagingVer' = 0
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, diskCorrupt, undoLen, redoLen>>

\* anchor PersistCrashMidStage: model-only — simulates process kill after writing temp file before atomic rename
PersistCrashMidStage ==
    /\ stagingVer > 0
    /\ stagingVer' = 0
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, diskVer, diskCorrupt, undoLen, redoLen>>

\* 6. Bounded Drawing Undo / Redo Stack
\* anchor DrawPush: src/core/drawings/drawings.k:223-231@7f6b37c
DrawPush ==
    /\ undoLen < MaxHist
    /\ undoLen' = undoLen + 1
    /\ redoLen' = 0
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, stagingVer, diskVer, diskCorrupt>>

\* anchor DrawUndo: src/core/drawings/drawings.k:234-243@7f6b37c
DrawUndo ==
    /\ undoLen > 0
    /\ undoLen' = undoLen - 1
    /\ redoLen' = IF redoLen < MaxHist THEN redoLen + 1 ELSE MaxHist
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, stagingVer, diskVer, diskCorrupt>>

\* anchor DrawRedo: src/core/drawings/drawings.k:245-254@7f6b37c
DrawRedo ==
    /\ redoLen > 0
    /\ redoLen' = redoLen - 1
    /\ undoLen' = IF undoLen < MaxHist THEN undoLen + 1 ELSE MaxHist
    /\ UNCHANGED <<bars, replayActive, replayCut, visibleLen, memVer, stagingVer, diskVer, diskCorrupt>>

Next ==
    \/ WsAppendBar
    \/ WsRejectStale
    \/ ScrollbackPrepend
    \/ ReplayEnter
    \/ ReplayStepForward
    \/ ReplayStepBack
    \/ ReplayExit
    \/ PersistMutate
    \/ PersistStageTemp
    \/ PersistAtomicRename
    \/ PersistCrashMidStage
    \/ DrawPush
    \/ DrawUndo
    \/ DrawRedo

Spec == Init /\ [][Next]_vars

\* ── Safety Invariants ──
TypeOK ==
    /\ Len(bars) >= 2 /\ Len(bars) <= MaxBars
    /\ replayActive \in BOOLEAN
    /\ replayCut \in 0..(Len(bars) - 1)
    /\ visibleLen \in 0..Len(bars)
    /\ memVer \in 1..MaxDiskVer
    /\ stagingVer \in 0..MaxDiskVer
    /\ diskVer \in 1..MaxDiskVer
    /\ diskCorrupt \in BOOLEAN
    /\ undoLen \in 0..MaxHist
    /\ redoLen \in 0..MaxHist

MonotonicBars ==
    \A i \in 1..(Len(bars) - 1) : bars[i] < bars[i + 1]

NoLookaheadInReplay ==
    (~replayActive) \/ (visibleLen <= replayCut + 1 /\ visibleLen <= Len(bars))

AtomicPersistenceValid ==
    (~diskCorrupt) /\ (diskVer >= 1) /\ (diskVer <= memVer)

UndoRedoBounded ==
    (undoLen <= MaxHist) /\ (redoLen <= MaxHist)

=============================================================================
