# INV-10 winning-claim settlement

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator. This projection proves the [INV-10](../../../../docs/reference/invariants.html#inv-10) receiver clock and previously paid penalty clause at the return of a positive `materializeRepairAuctionBids` iteration.

- `recorded_winning_write` binds the indexed bid ID, recorded bidder, finalized positive fill, fee removal ID, auction adapter and installed cohort. It reads back the debited lot count, bidder's resulting position pointer and cohort index row. `first_claim_writes` also proves the claimed bit, unclaimed count and credited index write. `repeat_claim` proves that a duplicate ID in the same public batch returns the same position again and leaves the first iteration's state intact.
- `open_receiver` looks up the old receiver through the winning bidder's actual prestate pointer. Settlement retains the live position, and the index move uses that same ID, distinct from the cohort. After the write, it follows the updated account pointer to the credited leaf and reads the independent ID-keyed penalty mapping again. If the old clock is open and the merged leaf stays distressed, it proves equality of the adverse observation, auction start, displayed start, elapsed time and paid amount at the transaction timestamp. The raw penalty record also survives. The paid amount is selected by the adverse observation's timestamp, even when a price expiry restart makes the displayed start later.
- `represented_receiver_write` uses TreeClock to derive the receiver's observed stamp at its actual touch after a same-batch cohort detach and rekey. It shows the credited threshold and observed stamp in the receiver's reinserted row and connects the returned clock to the index write. `standalone_receiver` uses CommittedClaim and the cohort's history to prove the fresh-ID branch inherits the cohort's adverse observation, displayed start and elapsed time, with zero paid penalty.
- The fixtures use a multiplier of 20,000 BPS and a 1,000-commitment economic minimum. The closing report gives a conservative price of ceil(101 × PRICE_PRECISION / 99). Rounding the base requirement up, then applying the multiplier and the two-unit REP grid, gives 2,042 REP per lot. One of two requested lots fills, exhausting the cohort. The cohort trace uses valid sealing, the prior takeover's receiver rekey and repair-position insertion, and a later adverse report after expiry. Its cohort stamp is 1 and the live winning bidder's stamp is 0. A partial takeover pays 100 REP against observation 1 at timestamp 1,000,100. The repeated third-party claim returns position 1 twice, credits it to 9,142 REP and 6,315 commitment, and reads back observation 1, auction start 1,000,100, display start 1,000,250, elapsed 200, and paid 100 both before and after the claim. Using the resulting principal and carried payment, the index's vested-minus-paid formula gives a budget of 413 at the same timestamp if the subsequent takeover reaches the reward calculation with that principal. The standalone fixture reads back a fresh position with observation 2, elapsed 50 and no paid penalty.

## Execution premises

The public iteration starts after the accounting checkpoint. Connecting it to a full call requires the checkpoint to succeed and frame the projected price, clock, penalty, ownership and auction inputs, the canonical ledger/delegate/index/auction bindings, sealed imports, an unexported bidder, and enough unclaimed count, funded lots and fee ownership. Settlement fees, released REP, retirement cash and fee entitlements must satisfy the source checks and checked arithmetic. The projection retains their live-or-dead pointer outcome and the fee bid identity. Fee amounts and balances are outside the projection.

The index mapping represents the actual position-to-node lookup, with live and retired status corresponding to the owner slot. Stored tree tags, checked arithmetic and casts must be valid, and fresh monotone IDs have default penalty and floor entries. The open branch assumes a live distinct receiver, a threshold below the observed price both before and after credit, and a prestate effective stamp different from the latest epoch. The operating price premise relates the ledger cache to the index observation and rules out the healthy clear in that branch. The standalone theorem takes a cohort history. The fixture derives the cohort read from the same seal, edits, acceptance and detach using CohortClock. The same-batch tree theorem takes represented roots and paths, with uniqueness and a successful source rekey and receiver touch. A distinct-batch realization uses the existing TreeClock batch frame and the Solidity-selected destination root.

The prior partial takeover fixture checks the reward arithmetic, residual capitals and keyed penalty write. It supplies the successful cure/transfer boundary with zero cure spare, a funded repair receiver, accepted report exposure and valid backing. Replay checks source correspondence through ordered clauses in compiled AST bodies and kernel-checks the Lean projection. The correspondence is manual and arbitrary EVM state reachability remains an execution premise.

## Focused replay

Run from the repository root.

```sh
python3 -IB formal/solidcore/inv10/ClaimSettlement/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

Replay pins the catalogue, compiler inputs and inherited proof sources to the baseline. It rebuilds the imported Lean modules and this proof in a temporary directory, treats warnings as errors, and checks the exact axiom set of each named local theorem and fixture.

## Lean 4.36 axiom delta

Under Lean 4.36 five reports lose an axiom; `replay.py` pins exactly the smaller sets.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv10.ClaimSettlement.standalone_receiver` | `propext, Classical.choice, Quot.sound` | `propext, Quot.sound` |
| `Inv10.ClaimSettlement.first_claim_writes` | `propext, Quot.sound` | `propext` |
| `Inv10.ClaimSettlement.recorded_winning_write` | `propext, Quot.sound` | `propext` |
| `Inv10.ClaimSettlement.repeat_claim` | `propext, Quot.sound` | `propext` |
| `Inv10.ClaimSettlement.poststate_read` | `propext, Quot.sound` | `propext` |

The 4.36 proof in `PublicClaim.lean` rewrites the receiver equations with `simp only` where Lean 4.28 used `rw`; the statements are unchanged and each new set is the old set minus exactly the removed axiom. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
