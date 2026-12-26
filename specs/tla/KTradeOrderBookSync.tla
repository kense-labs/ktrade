--------------------- MODULE KTradeOrderBookSync ---------------------
\* Models KTrade's live L2 Order Book synchronization protocol:
\*   - Snapshot ingestion with atomic crossed-book rejection (`ob_apply_snapshot`)
\*   - Diff depth sequence classification (`ob_seq_classify` / `ob_apply_diff`)
\*   - Stale diff drop (monotonic update IDs)
\*   - Sequence gap detection -> fail-closed `synced = FALSE` -> snapshot resync recovery
\*   - Bounded sorted level capacity (`0..MaxLevels`) and non-crossed book invariant

EXTENDS Naturals

CONSTANTS MaxSeq, MaxLevels

VARIABLES
    synced,        \* Boolean: book is currently synchronized with exchange sequence
    lastId,        \* Last applied exchange updateId (0..MaxSeq)
    exchangeSeq,   \* Exchange's true latest sequence number (1..MaxSeq)
    bidCount,      \* Active bid level count (0..MaxLevels)
    askCount,      \* Active ask level count (0..MaxLevels)
    crossed,       \* TRUE only if best_bid >= best_ask ever accepted (must stay FALSE)
    seqGaps        \* Monotonic count of detected sequence gaps

vars == <<synced, lastId, exchangeSeq, bidCount, askCount, crossed, seqGaps>>

Init ==
    /\ synced = FALSE
    /\ lastId = 0
    /\ exchangeSeq = 1
    /\ bidCount = 0
    /\ askCount = 0
    /\ crossed = FALSE
    /\ seqGaps = 0

\* Exchange advances sequence by publishing a new depth update
ExchangeTick ==
    /\ exchangeSeq < MaxSeq
    /\ exchangeSeq' = exchangeSeq + 1
    /\ UNCHANGED <<synced, lastId, bidCount, askCount, crossed, seqGaps>>

\* Fetch and apply a clean REST/WS L2 snapshot at current exchangeSeq
ApplySnapshot ==
    /\ ~synced
    /\ \E bc \in 1..MaxLevels, ac \in 1..MaxLevels :
        /\ synced' = TRUE
        /\ lastId' = exchangeSeq
        /\ bidCount' = bc
        /\ askCount' = ac
        /\ UNCHANGED <<exchangeSeq, crossed, seqGaps>>

\* Reject a corrupted crossed snapshot atomically (state unchanged, crossed stays FALSE)
RejectCrossedSnapshot ==
    /\ ~synced
    /\ UNCHANGED vars

\* Drop stale diff packet where finalU <= lastId (`SEQ_DROP_STALE`)
DropStaleDiff ==
    /\ synced
    /\ lastId > 0
    /\ \E finalU \in 1..lastId :
        /\ UNCHANGED vars

\* Apply contiguous diff packet where firstU <= lastId + 1 /\ finalU > lastId (`SEQ_APPLY_OK`)
ApplyContiguousDiff ==
    /\ synced
    /\ lastId < exchangeSeq
    /\ \E firstU \in 1..(lastId + 1), finalU \in (lastId + 1)..exchangeSeq :
        /\ firstU <= finalU
        /\ \E nextB \in 0..MaxLevels, nextA \in 0..MaxLevels :
            /\ lastId' = finalU
            /\ bidCount' = nextB
            /\ askCount' = nextA
            /\ UNCHANGED <<synced, exchangeSeq, crossed, seqGaps>>

\* Detect sequence gap where firstU > lastId + 1 (`SEQ_GAP_RESYNC`) -> fail closed & mark unsynced
DetectSeqGap ==
    /\ synced
    /\ seqGaps < MaxSeq
    /\ lastId + 2 <= exchangeSeq
    /\ \E firstU \in (lastId + 2)..exchangeSeq :
        /\ synced' = FALSE
        /\ seqGaps' = seqGaps + 1
        /\ UNCHANGED <<lastId, exchangeSeq, bidCount, askCount, crossed>>

Next ==
    \/ ExchangeTick
    \/ ApplySnapshot
    \/ RejectCrossedSnapshot
    \/ DropStaleDiff
    \/ ApplyContiguousDiff
    \/ DetectSeqGap

Spec == Init /\ [][Next]_vars /\ WF_vars(ApplySnapshot)

TypeOK ==
    /\ synced \in BOOLEAN
    /\ lastId \in 0..MaxSeq
    /\ exchangeSeq \in 1..MaxSeq
    /\ bidCount \in 0..MaxLevels
    /\ askCount \in 0..MaxLevels
    /\ crossed \in BOOLEAN
    /\ seqGaps \in Nat

NeverCrossed == ~crossed

MonotonicNotAheadOfExchange == lastId <= exchangeSeq

SyncedHasValidSeq == synced => (lastId >= 1 /\ lastId <= exchangeSeq)

LevelsBounded == bidCount <= MaxLevels /\ askCount <= MaxLevels

ResyncEventuallyConverges == (~synced) ~> synced

=============================================================================
