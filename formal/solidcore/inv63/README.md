# INV-63 at 3cb143ecc5

For each canonical capital ledger, the stored owner counter equals the number
of that owner's submitted bids whose capital claim bit is unset. Every
successful first capital claim of a positive fill installs the exact principal
and commitment into that bidder's position. A successful export therefore
requires a capital claim for every bid the exporting owner submitted, including
losers and refunded bids.

The catalogue also places the original winning lots in the bidder’s position
at export time. An authorized transfer can change that position after claim.
The existing auction fixture records a claimed bid with one lot of commitment
remaining with the bidder and one held by the acquiring owner. Export checks
the pending count and reads the current position. The fixture establishes the
ownership change, and the export conclusion follows from the delegate body.
[Ownership assertions](../../../solidity/ts/tests/statoblast/securityPoolCapitalAuction.test.ts#L225-L235)
· [Export delegate](../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L219-L233)
· [Catalogue correction, issue #1871](https://github.com/AugurProject/zoltar/issues/1871)

## Replay

Run from the repository with Python 3.10+, Lean 4.28.0 and native solc
0.8.35+commit.47b9dedd. The existing binaries can be reused by setting
`LEAN` and `SOLC_035` to their paths.

```sh
bash formal/solidcore/inv63/replay.sh
```

The driver checks the live Solidity source bytes against the pinned Git tree,
type-checks that tree with solc, and checks ordered AST statements, selected
modifiers and the declaration-resolved counter and claim-bit references. It
generates the Lean counter and amount rules in scratch space, checks the new
proof, audits the exported theorems' axioms, and removes its scratch files.
The package uses Lean's built-in libraries and requires no replay of other
invariants.

## Solidity correspondence

The projection and its proof concern one canonical capital ledger at a time.
Different ledgers have separate owner storage and bid-ID namespaces. The
following correspondence is a source audit. The executable binding checks its
principal statements and pins the rest of the audited source by Git blob ID.
Lean proves the induction over the projected transitions.

| Transition | Source binding |
| --- | --- |
| Initialize and route | `SecurityPool._createCapital` creates and initializes the fresh universe-bound ledger and stores it in `capitalLedger[universeId]`. `prepareForkChild` permits a single child ledger, in import mode. The coordinator's guarded `_start` binds at most one adapter to that child. The adapter constructor resolves the same capital ledger and deploys a private controller-bound auction engine. The fresh counter and bit mapping default to zero and false. |
| Submit | `SecurityPoolRepairAuction.submitBid` passes the immediate caller to the engine and to `registerRepairAuctionBidder`. The controller-only engine increments its bounded ID sequence and records that caller in the newly allocated bid. The ledger admits only the coordinator's selected adapter for its bound universe and adds one using checked uint64 arithmetic. Overflow or any later revert unwinds the earlier engine write. |
| Activate | The coordinator finalizes the selected adapter, forwards any positive fill and the two per-lot rates to cohort installation, and only then finishes capital import and marks the child ready. A successful capital claim requires import to have finished. The adapter's early-refund view can expose a zero-fill bid before finalization, but a canonical ledger cannot claim it during import. Once finalized, engine price-time order, recorded bidder, and clearing remain fixed. |
| First claim | Both the batch entry point and the bid takeover entry point use the same materialization delegate in ledger storage. Feed-sponsored calls retain that path. The delegate resolves the bidder through the canonical adapter's bid record, tests the bid-ID bit, flips it once, and subtracts one from that bidder's counter using checked arithmetic. The zero-fill branch returns before moving any lots. |
| Install a winner | The delegate settles the bidder's existing account and requires the bidder to be unexported. It multiplies the fill by the cohort's REP and commitment rates and moves those amounts out of the cohort via `moveRepairAuctionShare`. The index creates a fresh position owned by the bidder when the bidder has no live position. Otherwise it credits the existing live position selected by that bidder's account. The position setters preserve ownership: authorization and import create for the account owner, takeover split uses the receiver owner, settlement can clear the pointer, and materialization uses the recorded bidder. The delegate stores the resulting position ID in that bidder's account before returning. |
| Repeat, refund, failure, and other calls | A repeated claim returns the account position before either tracked write. Refunding sets the engine's distinct `settled` bit and leaves the bid record available for capital claims. Ordinary capital and fork operations have no write to the owner count or claim bit. Failed claim suffixes, failed batch items and failed takeover suffixes roll back the preceding writes when their enclosing operation reverts. |
| Export | The coordinator freezes the ready source, exports through the canonical parent ledger for `msg.sender`, then records the choice. The delegate checks the same owner's stored counter before settling and reading that owner's position. EVM call semantics preserve the ledger storage across the delegate call and propagate a delegate failure through the wrapper. |

For the projection's ordering, the adapter's collateral pull is before bid
registration, and its own reentrancy guard also covers finalization. A child
with that adapter cannot become ready in a callback during submission, since
readiness requires finalizing the adapter. Capital materialization checkpoints
before its tracked writes. From the first-claim writes through installation,
its external work uses the canonical index and the adapter's fee-accounting
path, which has no token transfer or arbitrary recipient callback. A batch or
takeover is projected in successful execution order, with EVM rollback applied
at the enclosing call boundary. Unrelated ledger operations project to frames.

`export_submitted_history` is the end-to-end theorem over successful submission
history. `reachable_valid` gives the owner-indexed equality at every reachable
prefix, and `pending_blocks_export` states the exclusion directly. The
installation receipt records the credit at claim time. Later authorized capital
operations can change the position's balance, so the receipt makes no claim
about permanent ownership of unchanged balances. The proof uses the actual
clearing as an input and does not establish clearing-price optimality,
claim liveness, or full EVM execution.
