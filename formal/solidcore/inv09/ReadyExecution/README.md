# INV-09 normal request and Ready execution

The [proof](Execution.lean) targets the published INV-09 clauses at main
`4e35331bcc` (the property text is unchanged since `2241065faf`). The request cut starts after settlement and any cure, immediately
before the index request. Its output cut precedes the ledger's optional service.
The Ready cut starts at the preview after the caller checkpoint and ends after
the ledger has credited released REP and, for a partial exit, replaced and
cleaned up the surviving position. Price and demand are read from the same
decoded ledger at each Ready cut.

- `request_execution` applies the normal order allocation to the incoming
  reservation history, follows the checked sync, and derives the committed point
  value by executing and subtracting adjacent Fenwick prefixes. Detach and
  insertion identify the selected leaf in the next cohort at its old price.
  The mixed-mode getter falls by exactly `K - target` when the selected leaf is
  healthy and stays level otherwise. The healthy selected leaf contributes
  `target` at that same price and still reports its original full commitment.
- `ready_full_execution` follows the checked clear and full removal. It derives
  the earlier-order prefix, a zero point at the committed cut, and a fresh
  `totals().healthy` result that covers the ledger's `demandAttoEth()`.
- `ready_partial_execution` reads the repricing operands from the interim live
  account. The final account preserves REP and exposes the retained commitment
  at the rekeyed price. The committed writer history supplies the incoming
  canonical key. With the new checked price computation, that key establishes
  that an initially healthy leaf still contributes its retained commitment
  after the move to active. The proof derives the same backing and reservation
  readbacks as for full Ready.

[Getters.lean](Getters.lean) constructs the cursor traversals and checked
additions from represented roots and an arithmetic fit bound. ReadyRead
supplies the preview and edit composition. ReservationHistory supplies order
assignment, bucket updates and prefix interpretation. QueuedOrder supplies
the positive order of the queued Ready position. The Ready proofs derive the
queue frames from the side-write lists and the explicit nonqueue payload
writes. The selected point is cleared before the two possible active
reinsertion syncs, whose zero-amount arms have no writes.

For a ready, unforked universe with a valid price and cash-funded book, `SecurityPoolServices.availableMintCapacity` (main moved this helper from the removed `SecurityPoolPurchase`) subtracts live demand from mixed eligibility with a floor at zero. At fixed demand and price, the new capacity is the old capacity minus the removed eligible amount, also floored at zero. The Services purchase checks its cash against this result after checkpointing. Other purchase guards still apply. The replay checks both a positive remaining capacity and a reduction that crosses zero.

## Replay

From the checkout root, with native solc 0.8.39, Lean 4.36.0 and the pinned
Anvil 1.5.1 binary:

```sh
python3 -IB formal/solidcore/inv09/ReadyExecution/replay.py \
  --solc /path/to/solc-0.8.39 \
  --lean /path/to/lean-4.36.0/bin/lean \
  --anvil /path/to/anvil
```

Replay checks the pinned catalogue and compiler inputs, audits the typed
source boundaries, and rebuilds the proof imports in scratch before auditing
the exported theorems' transitive axioms. The [fixture](ReadyFixture.sol) uses
the existing capital accounting harness with the production ledger, index and
delegates. On main it deploys the five shared module implementations and the
harness components clone them, as `solidity/ts/testSupport/boundClones.ts` does. Two owners deposit 4.2 and 10.5 REP to back 4 and 10 units of
commitment at price `1e18` and multiplier 10,500 BPS. Live demand initially
keeps both requests queued. The second request lowers mixed eligibility from
10 to 6 while full eligibility remains 14. After the accounting harness
lowers demand to 6, the partial request is Ready with exactly 8 spare covering
4 ahead and its own 4 reduction. The later full service is Ready with exactly
4 spare. The fixture checks the price, demand, both eligibility modes, queue
readbacks, account fields, repriced key and released REP with exact assertions.
It uses the repository's main compiler profile (`shared/main_sources.py`) for
the imported WETH9, Multicall3 and OpenOracle sources. The fixture does not deploy or call OpenOracle.

## Proof boundary

This is a proof over source-bound execution projections. For a concrete
execution, the caller must identify the canonical ledger, index and owner
binding, decode the shared storage cuts, and supply the checked index
arithmetic and structural edit trace. The incoming order watermark, batch and
key correspond to the same decoded index. The request entry frame represents
the effects around the single normal assignment through the insertion. The
Ready side writes must be disjoint from the queue mappings, with packed words
and mapping keys decoded consistently. The cuts carry the economic and
position-ID histories, and the incoming live writer history agrees with the
decoded economic words. The public totals read first adds the three selected REP words and the three full commitment words. Both sums must fit uint256, including when the healthy projection is zero. ReadyReadback derives the returned triple under those two explicit bounds and the eligibility bound. The diagnostic prefix
reads require the stated uint256 fit bounds. The Ready theorem consumes the
actual successful preview, including its cursor and prefix reads, at the
captured price and demand.

An arbitrary bytecode trace-to-projection theorem, authorization, checkpoint
and cure behavior, token custody, fork/import service, and behavior across
price changes are outside these cuts. The fixture exercises the public normal
path with a fixed price and harness-supplied demand changes. It is independent
execution evidence for the source correspondence.
