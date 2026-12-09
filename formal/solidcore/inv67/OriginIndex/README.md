# The active origin book releases maturity weights exactly in scaled units

For a canonical, unsealed settlement book created by `createBook`, the net scaled cash equals the outstanding unit weight at every committed prefix. A partial maturity reservation of `u` units therefore moves exactly `u` scaled cash out of the active book. The raw transfer can still round down. This discharges the scaled divisibility condition for every such origin-book reservation, however many questions are involved.

## Source argument

The [book](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol) starts with zero cash, units, and fee remainder and a 1:1 target. Write `C` for its raw cash, `W` for its units, `r` for its fee remainder and `S = 10⁹`. The induction preserves `W + r = C × S` and `r < S`.

- A first mint creates `d × S` units for deposit `d`. At positive weight, the settlement charges the pre-mint value of credited units rounded up. At a 1:1 net index that value equals the credited units. Both the credited amount and the excess sent to carry come from the same deposit. The upper bound on the credited amount follows from the existing question quote and its ceiling, including the first issue on a new question. [Pricing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol) · [INV-66](../../inv66)
- Fee accrual and a charged resolution fee remove units through `_chargeFees`. Each removes the same amount of scaled backing. `_carryDust` and the fee split preserve the full quotient and remainder. Moving out previously accrued fee escrow changes the escrow tally independently of active cash.
- An active burn and a funded maturity reservation use `_releaseUnits`. A partial release moves the raw quotient to the redeemer or frozen book and adds its residue to carry. A whole release empties the active book and resets its target to 1:1. A previously frozen redemption debits its separate frozen entry. The final bulk freeze with dust retention belongs to the sealing operation, whose returned state is outside the unsealed domain. [Settlement math](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol)
- With the 1:1 target, combining the stored weight and remainder yields a required raw cash balance exactly equal to `C`. The settlement rechecks the strict deficit after its checkpoints. Thus a successful repair cannot increase cash on this history. A call whose enclosing frame reverts leaves its entry state intact. [Repair](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol)

`reachable_exact` checks the arithmetic induction over these projected writers. `passive_cut_exact` applies it to the value used by a reservation. The implementation-to-history correspondence uses the pinned Solidity sources, ordinary mapping isolation and committed-call semantics. The runner also invokes the existing Solidity arithmetic binder. Child books inherit source weights and take independently supplied raw cash, so their opening index requires a separate argument. The final redemption also pays the active book's carry. The deposits-only endpoint across those payments and remaining positions is a separate obligation in INV-67.

## Replay

From the repository root, run `bash formal/solidcore/inv67/OriginIndex/replay.sh` with Lean 4.36.0 and native solc 0.8.39 on PATH, or set `LEAN` and `SOLC_039` to their executables. The runner checks the source baseline, recompiles the arithmetic binding, verifies the induction, and compares both theorem axiom reports.
