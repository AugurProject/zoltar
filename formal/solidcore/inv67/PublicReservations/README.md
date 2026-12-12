# Public complete-set histories with passive maturity reservations

`deposits_only` bounds the actor’s realized raw payouts plus its actual endpoint quote sum at each covered prefix. It includes purchases for the actor or another recipient, positive redemptions, and zero burns that reserve an entire mature question. A reserve can move any positive weight up to the whole active book. The unconditional `allowance` conclusion gives the reservation-adjusted upper bound and the corresponding run, with the original call’s deposit and payout operands. [Certificate](Certificate.lean) · [INV-67](../../../../docs/reference/invariants.html#inv-67)

## Public operations and the accounting trace

Each active row tracks the three actual token balances and a proof-only count of complete sets the payer has directed to another account since this sequence began. The arithmetic comparison position owns the actor’s actual complete sets plus that count. At every mint, the comparison position increases by exactly the number of shares issued. A burn must succeed against the actual balances and decreases the comparison position by the same amount. The book’s cash, escrow creation, carry, units, question supply and raw cash transfers are identical for the comparison and actual positions. The induction derives comparison ownership within supply from the physical book fields, the opening balances and the selected token operations. [Projection](Projection.lean) · [Recipient-address binding](../OrdinaryPrefixes/bind_recipient.py)

Positive comparison holdings imply a zero question deadline. A successful positive burn therefore uses the ordinary active write at the selected ledger. Scheduled rows can already exist when the sequence begins. They retain zero actual and comparison holdings. When a zero burn checkpoints an unfrozen positive-unit question strictly beyond its nonzero deadline and minimum cutoff, the first checkpoint reserves its exact cash and units. The zero burn pays nothing; the second checkpoint observes the frozen claim. The active row moves to the frozen list with its original supply and balances. Future freezes, burns and mints act on the updated residual book. Already frozen rows and zero burns that reserve no units leave the accounting unchanged. [Dedicated zero-burn reserve](../Reservation/Proof.lean) · [Public route analysis](../ScheduledClaims/README.md)

`project` constructs a `Reservation.Run` over the same list of public call operands, including full raw deposits for gifts and the actual amounts paid on burns. It preserves the order of every effective reservation among those calls. `endpoint` prices each actual active position through the stored or through-clock read, including the empty and last-book branches. Since the comparison holds at least the actual claim, its quote bounds the actual quote. All frozen actual actor reads return zero, including any inherited foreign-source entries. [Endpoint inequality](Endpoint.lean)

## Matching escrow across public calls

`World.escrow` is the current book’s stored fee cash plus the cumulative amount already collected from that book. The cumulative counter can start at zero at the opening boundary. The source first moves each whole raw unit of rounding proceeds from active cash into fee escrow. The settlement’s post-operation collection subtracts the collected amount from stored fees and owes it to the universe's capital ledger (`owedCapitalFeesAttoEth`). This collection preserves gross excluded collateral, active cash and the actor’s accumulated redemption payouts. A later `withdrawCapitalFees` by that capital ledger can reset the owed balance. The book-specific historical collection counter continues to include that amount. Neither capital’s balance nor the owed balance determines the actor’s redemption value. [Counter induction](Escrow.lean) · [Bound Solidity bodies](bind_escrow.py)

The counter induction handles arbitrary interleavings of escrow creation and collection. Across those frames, gross escrow increases exactly by total new charges, and active cash decreases exactly once by that amount. The separate redemption transfer pays the actual redeemed cash to the actor. [Settlement pricing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol) · [Settlement custody](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol)

## Coverage and remaining premises

The deposits-only bound applies whenever one of these conditions holds for this opening and this endpoint.

- The funded opening came from a projected canonical origin-book history, or its net scaled cash is an integer multiple of opening active units.
- At most one effective reservation occurred, at any opening index, or each removed question has an exact proportional scaled release at the opening index.
- With opening weight `W`, opening net cash `N` and removed weights `uᵢ`, the sum of remainders `(uᵢ × N) mod W` is below `W`. Another sufficient case is that total removed weight is below `W` and the remainder sum is below `scale × W`. [Aggregate certificate](../AggregatePrincipal/README.md)

For other opening/cut combinations, the checked raw bound is deposits plus `floor((opening active potential + reservation charges) / scale)`. The package does not establish a zero allowance for arbitrary inherited child openings with multiple inexact cuts.

The public projection starts on an existing operational, unsealed, funded book with zero actual actor holdings and zero proof counters. It assumes well-formed physical units and supplies, backed carry, the funded target and accurate identities at accounting boundaries. Match actual clocks, deadlines, frozen IDs and successful token transfers to the registered question keys. Include all actor positions in the endpoint reads. A question first registered during the sequence can be listed with its zero opening mapping state and empty balances. Time may advance when holding-fee accrual and quote-time fee projection debit zero units. Reporting, forks, top-ups, transfers and additional operations during callbacks fall outside the specified call sequence. The physical storage-to-call projection and pre-opening history are independent obligations.

## Replay

From the repository root with native solc 0.8.39 and Lean 4.36.0, run

```sh
bash formal/solidcore/inv67/PublicReservations/replay.sh
```

Set `LEAN` and `SOLC_039` to select the binaries. The replay verifies the underlying source bindings, rebuilds the public, reservation and aggregate dependencies and checks six theorem axiom reports. Passing an optional empty scratch directory outside the repository retains the compiled dependencies and `PublicReservations/Certificate.olean` there for downstream proofs.
