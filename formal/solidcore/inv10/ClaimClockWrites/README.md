# INV-10 winning-claim clock writes

The proof targets Solidity at main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator.
[ClaimClockWrites.lean](ClaimClockWrites.lean) connects the selected receiver
history to reads from the recorded bidder's owner account after the winning
claim. The caller can be a third party.

- `unused_position` starts with zero index storage. It proves that a key
  greater than `lastPositionId` has both a zero node binding and a zero
  penalty record. The index allocates sequentially. A nonzero penalty write
  occurs only after takeover reads a nonzero adverse observation, which
  requires a nonzero node. A merge can delete a penalty record. The induction
  allows arbitrary values for the penalty operands at a bound position.
- `standalone` and `standalone_elapsed` use this history to derive the
  penalty read at a newly allocated ID. A standalone winner inherits the
  cohort's observation and elapsed time. Its opening paid penalty is zero.
- `matched_after_accept` follows a healthy acceptance through the selected
  batch's lazy tree update. If the winning credit makes that receiver
  distressed, its auction starts at the claim. The proof compares the real
  owner read with the bidder-alone owner read for the same winning bid. At
  a common later timestamp, the actual elapsed time is the time since the
  claim, and the same principal vests no faster than in the standalone
  case. Both sides use the production one-hour cap. This later-time
  comparison frames the post-claim storage.
- `replace_history` follows a live receiver through its detach, rekey and
  reinsertion, then evaluates the compiled ledger or delegate clear guard.
  A stale replacement preserves its clock even when the new threshold meets
  the cached price. A fresh healthy replacement stamps the current epoch.
  `stale_rekey_then_claim` starts with an open episode and reads the selected
  receiver after a subsequent winning merge under the same report. When
  that merge leaves the receiver distressed, its observation, auction
  start, displayed start and paid amount refer to the original episode.
  Elapsed time uses that original start, even if the intervening stale
  rekey made the receiver temporarily appear healthy at the cached price.

The existing [ReceiverHistory](../ReceiverHistory/README.md) proof covers
later recoveries, including a return to the same numerical price, as well
as transfer, ordinary creation and import histories. Its historical replay
targets the earlier implementation. This replay generates the current
replacement guard from the typed AST for both production callers and
rebuilds the proof imports at the stated baseline.

## Scope of execution correspondence

The penalty induction consumes a projection of writes to one canonical
index. The replay checks the Solidity writers of the counter, position
binding and penalty fields. The positive winning fill, installed cohort,
ledger/report correspondence, unique represented trees, successful tree
edits, and selected owner, ancestor-tag and penalty storage reads still
come from the concrete call. In particular, the stale-rekey proof requires
the same report and the matching selected position at the later claim.
The time comparison uses equal principal. Absolute payouts also depend on
each position’s principal.

Applying these results to every successful canonical Solidity call still
requires a theorem constructing the writer histories, storage representations
and call/return bindings from the execution. The source checks and kernel
proofs in this package leave that correspondence open.

## Replay

From the repository root with native solc 0.8.39 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv10/ClaimClockWrites/replay.py \
  --solc /path/to/solc-0.8.39 --lean /path/to/lean-4.36.0/bin/lean
```

The runner verifies the pinned compiler inputs and proof imports and
rebuilds them in a temporary directory. The six public results are
compared with their exact transitive axiom reports.

## Lean 4.36 axiom delta

Under Lean 4.36 two reports change; [axioms.txt](axioms.txt) pins exactly these deltas.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv10.ClaimClockWrites.standalone` | `propext, Classical.choice, Quot.sound` | `propext, Quot.sound` |
| `Inv10.ClaimClockWrites.replace_history` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

`standalone` no longer needs `Classical.choice`, like `Inv10.ClaimSettlement.standalone_receiver`. For `replace_history` the axiom enters through Lean core: `replace_history` → `Nat.instLawfulEqOrd` → `Nat.instTransOrd` (`Init.Data.Order.Ord`) → `Classical.choice`. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
