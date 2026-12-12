# INV-12 first-recovery journal

[Journal.lean](Journal.lean) composes ChildSlots, RecoveryBoundary, FullAllocation
and Delivery at baseline 465ebb92f130d693198d33bdc61a204feffa4ca2. The trace
contains the coordinator prefix before the target's first freeze, the freeze
cut, committed entries after the cut, and a terminal occurrence at the first
successful target recovery's funding write. A freeze within the first choice
or recovery uses the cut between freezing and the subsequent body.

- **Frozen and exported commitment.** The active, current and next roots supply
  the frozen inventory. An absent current batch contributes zero. The same
  choice records feed ChildSlots, RecoveryBoundary and the inventory run.
  Frozen commitment equals exported commitment plus residual commitment.
- **Delivery.** The engine path identifies the bid whose receipt supplies the
  bidder and winning fill. The exact piece moves from the cohort to the
  bidder's settled position, with other owners' live commitments preserved.
  Export removes that owner's pieces from the residual inventory. The physical
  parent leaf survives the export.
- **Recovery.** The global coordinator's assigned cash and each queried target
  slot's backing, commitment and gross cash match the recovery fold.
  Cross-source key separation gives prepared source ownership and excludes
  foreign writes to those slots. The distinct chosen keys include positive
  choices that round to zero. Same-source aliases share one cumulative floor.
- **Cash.** For positive frozen commitment K, the initial neutral basket
  satisfies K × neutral = cash × residual commitment + sum of child
  rounding remainders. If choosing owners cover all frozen pieces, the
  residual is empty and initial neutral cash is at most b−1 raw units for
  b > 0 distinct chosen keys. The deadline excludes choices in the recovery
  block itself.

## Source cuts and remaining premises

1. **Freeze.** The coordinator caches sealed settlement cash and frozen capital
   commitment. The ledger checkpoints before reading index totals. Represent
   the reachable live positions exactly once across the three roots, with
   stored aggregates and the actual current-batch sentinel. The represented
   cohort leaf must be partitioned by its outstanding positive fills with
   unique canonical bid IDs. Detached retirement leaves and released REP
   contribute no live commitment.
   [Coordinator freeze](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L198)
   · [Ledger freeze](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L413)
   · [Index totals](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L490)
   · [Current root](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L306)
2. **Delivery and export.** Use the same installed auction, bid ID, engine
   path, bidder, fill and per-lot rates for the bid read, fee removal and
   index transfer. The delivery witness starts after checkpointing. Bind the
   engine path to the canonical bid ID and match the unique outstanding
   piece. Match the frozen lot’s fill and commitment per lot separately to the
   delivered live lot count and commitment per lot. The inventory proof uses
   their product, so exact operand identity is an additional source premise.
   Check the settled recipient commitment at materialization and the
   settled commitment returned at export against the live position projection.
   At export, the actual pending count must cover every still-unmaterialized
   winning piece for that owner. Losing bids can also contribute to the count.
   Zero-fill and repeated claims move no commitment. A takeover suffix or
   other intervening operation needs evidence that it frames the represented
   live liability and pending-bid correspondence.
   [Bid read and fee removal](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L184)
   · [Materialization](../../../../solidity/contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol#L42)
   · [Index move](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L193)
   · [Settlement](../../../../solidity/contracts/statoblast/SecurityPoolCapitalState.sol#L169)
   · [Export](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L219)
3. **Coordinator.** Start the global slot projection from construction and
   include all committed slot-affecting actions in order. Bind each source
   seal to its first freeze, and each choice to its actual owner, outcome and
   export payload. Include a choice only after the child import and enclosing
   transaction succeed. Preserve the ordered gross write and assigned delta.
   Supply canonical wiring, ABI widths, positive native fork times, readiness
   at first freeze, successful checked arithmetic, and rollback. Calls on
   other projected paths require the corresponding frame across their callees.
   [Choose](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L216)
   · [Prepare](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L241)
   · [Child import](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L242)
4. **Keys.** Specialize the key to Inv11.ChildSlots.nativeKey for Solidity.
   Keccak-256 hashes the two ABI words for the uint248 parent and uint256
   outcome. The cast keeps the low 248 bits. Supply trace-local separation
   across different sources for the requests that can prepare or allocate
   and for the queried keys. This condition permits same-source aliases.
   Native token provenance needs separate evidence when a token already
   occupies a key.
   [Native entry](../../../../solidity/contracts/Zoltar.sol#L186)
   · [Key expression](../../../../solidity/contracts/UniverseIds.sol#L5)
5. **First occurrence.** The target prefix has no successful recovery entry.
   The source projection must establish completeness up to that cut. The
   inclusive deadline guard precedes the initially false recoveryFunded branch,
   which writes cash minus assignedCash. A late failure can roll back that
   write. The claim here concerns the initial basket in the first committed
   attempt, before withdrawal and payout processing.
   [Recovery entry and funding branch](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L397)

Replay checks source identity and the source projection points. The bullets
above are the remaining storage-to-journal obligations for an EVM application.

## Focused replay

Use Git, Python 3.10+, Lean 4.36.0, native solc 0.8.35, and a built
SolidCore checkout with its Lake dependencies. The driver accepts tool and
checkout paths from any working directory. It verifies the baseline inputs,
runs focused Solidity source binders, builds proof imports and examples in
scratch storage, and audits theorem axioms. The key modules use the verified
ChildSlots build of SolidCore commit e35dfa436c3855f16a9ed15d251ec5c640dd4399
and its pinned EVMYul dependency.

```sh
# Fetch any missing baseline objects in a shallow checkout.
for revision in 465ebb92f130d693198d33bdc61a204feffa4ca2 \
                e5062a58ccb8998d876ea3bea7210f2977846abb \
                0d30b3e750296a8fffaa37781407a6829cfcaa63 \
                708df98748e892a422b76b56dd1a8f89ce926134; do
  git cat-file -e "$revision^{commit}" 2>/dev/null || git fetch --depth=1 origin "$revision" || exit 1
done
python3 -IB formal/solidcore/inv12/Journal/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35 --solidcore /path/to/SolidCore
```

[Examples.lean](Examples.lean) checks a three-root cut, a winning bid merged
into its ordinary owner position, an intervening foreign allocation,
same-source aliases, a zero-gross chosen key, and first recovery exactly at
the deadline with one raw unit of dust. A separate example checks that an
outstanding winning bid blocks export of an owner's existing position. The
interleaving uses a small explicit key function to exercise aliasing. The
native ABI vector checks Keccak truncation on asymmetric high-bit words.
