# INV-67 at the realized child-book exchange rates

At a prefix whose remaining portfolio quote equals all remaining active cash, the deposits-only bound holds **if and only if** the following scaled-cash inequality holds.

    actual passive releases + mint and redemption dust ≥ opening net cash + carry already paid on last redemptions

This includes an empty active book. The right-hand test uses each reservation's actual pre-write price, including increases since opening. Its operands can be read from the accounting writes independently of the actor's cumulative deposits, withdrawals and terminal quotes. The same test suffices at every other endpoint. [Lean theorems](Realized.lean) · [Required property](../../../../docs/reference/invariants.html#inv-67)

## Accounting

Every funded `Reservation.Run` has a `History` whose entries come directly from the selected operation. A reservation of weight `u` records `floor(u × current net cash / current weight)` scaled units. The frozen entry receives the raw quotient, while the fractional part goes through carry. A whole reservation credits the old net value and transfers the whole raw balance, including the old carry. A mint records `mintDust` on its actual credited units. An ordinary partial redemption records the remainder of its actual scaled release. An ordinary last-unit redemption records its entire pre-call carry separately as paid.

Let `E` be cumulative excluded raw fee cash plus the sum of actual frozen cash entries. Collected fee escrow remains excluded when Services forwards it. A modeled book's total raw cash is its active cash plus `E`. `History.accounting` proves both identities exactly.

    closing E × scale + closing carry + previously paid carry
      = opening E × scale + opening carry + actual releases + dust

    closing total raw cash + withdrawals = opening total raw cash + deposits

For a mixed endpoint, `realized_bound` also credits current net backing outside the actor's claims. That amount is current net cash minus the aggregate unit claim valued at the **current** net price and rounded down. Whenever every individual question claim falls short of the entire active weight, its public quote excludes the book carry. The proof uses the resulting strict one-raw-unit margin. A full-paying endpoint can consume all carry and has the exact test above. The accounting starts from the original question and owner projection. The gift-aware public correspondence uses that same reservation history. [Public reservation correspondence](../PublicReservations) · [Scheduled question reduction](../ScheduledClaims/README.md)

## Consequences of child funding

`surviving_near_integer` allows arbitrarily many cuts from an opening with `N = kW + e`, where `N` is net scaled cash, `W` is weight, and the total excess `e` is at most one raw unit in scaled cash. If the total newly frozen weight is less than `W`, the actor's withdrawals plus remaining quotes stay within deposits. For a newly frozen weight `u`, its opening-ratio numerator remainder is bounded by `u × e`. The bound on their sum follows from the total weight, independently of the number of questions.

- `integral_target_repair` derives the needed excess bound directly from a full repair to an integer target, using the source's nested ceilings with the actual weight and carry. If an integer target is `k`, the repaired net cash exceeds `kW` by less than one raw unit. The theorem applies when the sequence opens on that repaired state. [Repair and target projection](../../inv46/ChildFunding/README.md)
- `funded_origin_child` starts with an origin writer history, then considers a partial seal-time bulk reserve of `u` units, including `u = 0`. The funded child inherits the post-seal weight. The child funding cap and funded read at its inherited ratio force opening gross cash to equal the post-seal parent's gross cash. The fresh child carry is zero. Its excess above scaled index one equals parent carry plus `u mod scale`. The surviving-weight theorem applies when their sum is at most one raw unit. In particular it applies without a seal-time release. [Origin history](../OriginIndex/README.md) · [Child creation and sealing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol)

An arbitrary opening later in a child's history has a current net rate resulting from intervening successful operations. A fork from a funded nonempty parent snapshots its **gross** cash and weight. A fork from runoff inherits the stored target. A whole-deficit repair fixes a rounded cash requirement and preserves the then-current units, target and carry. It protects questions already mature at the repair timestamp before changing the cash. The child inherits the parent's remaining question and finality roots. Its finality clock and the guard on each frozen ID determine when each individual weight can move. None of these source rules compares cumulative realized releases and dust with the starting net cash and carry paid on later last exits. The exact whole-cash inequality is the remaining implication for unrestricted nonintegral child histories. This package establishes neither that implication for every reachable child nor a violation. [Funding target](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol) · [Public repair](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol) · [Finality](../ScheduledClaims/README.md)

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.39, run

```sh
bash formal/solidcore/inv67/RealizedPrincipal/replay.sh
```

Set `LEAN` and `SOLC_039` to executable paths as needed. The replay verifies the Solidity source baseline, rebuilds the settlement arithmetic and imported accounting proofs, and checks all nine axiom reports.
