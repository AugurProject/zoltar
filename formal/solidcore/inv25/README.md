# INV-25 — Partitioned ordinary payouts

At `da63b76ac74ccd4c8074e9377f87955baeadc20a`, a successful ordinary
winning withdrawal over `[a,b]` pays the difference between the cumulative
payouts at `b` and `a` and burns the difference between the cumulative burns.
`Inv25.split` proves both identities for a cut anywhere in that interval.
`Inv25.partition_totals` proves the pair of identities for any finite
contiguous ordered partition, including repeated cuts. `Inv25.whole`
specializes the unsplit withdrawal to the prefix starting at zero.

## Cumulative curves

For fixed binding capital `B`, winning balance `W`, actual settlement
fork threshold `A`, and non-decision threshold `T`, define:

- `C = B + floor(B / 2)` and `E = min(W, C)`.
- `R = floor(3B / 5)` and `D = floor(2B / 5)`.
- When `E > 0`, gross payout at coordinate `x` is
  `x + floor(min(x, C) * R / E)` and cumulative burn is
  `floor(min(x, C) * D / E)`. When `E = 0`, gross payout is `x`
  and cumulative burn is zero.
- When `A < T`, cumulative payout is `floor(gross(x) * A / T)`.
  Otherwise it is gross payout. The burn curve has no threshold scaling.

`allocated_prefix` derives those curves by passing `(x,x)` to the
allocated helper. The allocated helper's interval start becomes zero, so
its eligible quantity is `min(x,C)`. `ordinary_interval` then uses
the verifier's two prefix calls to derive the interval difference.

The cap, division by eligible principal, addition of principal, and
conditional payout scaling preserve order. Both endpoint subtractions
are therefore exact, and the sums telescope independently. This includes
cuts below, at, and above the cap, and across any plateau or jump caused
by rounding. For example, with `(B,W,A,T) = (5,19,4,7)` the burn over
`[6,7]` is one attoREP and the payout over `[8,9]` is zero. Splitting
`[0,19]` at 6, 7, and 8 still gives payout 12 and burn 2.

## Source correspondence

The binder checks the exact Solidity bytes used by this manual projection.

| Solidity path | Correspondence |
| --- | --- |
| `EscalationGameProofVerifier.computeOrdinaryWinningWithdrawal`, `computeAllocatedWinningWithdrawal`, `EscalationGameTypes.sol`, `Constants.sol` | `ordinary` subtracts `amount` from the cumulative coordinate, evaluates the allocated helper twice, and subtracts each component independently. `allocated` implements the eligible deposit clamp, the zero-principal branch, both inner budget floors, both allocation floors, and the conditional final payout floor. |
| `EscalationGameFactory`, `EscalationGameState`, `EscalationGame` | The factory supplies the immutable proof verifier and game delegate wiring. Game initialization sets the non-decision threshold. |
| `EscalationGame.previewDepositOnOutcome`, `EscalationGameProofVerifier.computeAcceptedDepositAmount`, `EscalationGameDepositDelegate._recordDeposit` and `_appendDeposit` | The preview returns the accepted amount and old balance plus that amount, including recomputation after a tie trim. Deposit recording saves the same amount and cumulative coordinate in the node, updates the balance, and records the settlement fork threshold after any surplus burn. The wallet route through `QuestionLedgerDelegate.depositWalletRep` passes the previewed pair via `recordDepositFromQuestionLedger`. |
| `EscalationGameSettlement.settleOrdinaryGame` and `EscalationGameDepositDelegate.settleOrdinaryGame` | Initialization requires an ordinary final resolution, invokes the verifier on `(W,W)`, reserves payout plus burn, and marks ordinary settlement initialized. The sweep also enters this delegate path. Surplus retirement is a separate burn. |
| `QuestionLedger.withdrawFromEscalationGame`, `EscalationGameSettlement.withdrawDeposit(uint256,...)` and `_claimDepositForWinning`, `EscalationGameCarry._consumeLocalDeposit` | The ledger routes the local index to the game. A finalized ordinary game initializes settlement before the winning claim. Consumption returns the stored node pair and updates consumption and unresolved-principal accounting. The winning claim debits payout plus burn from the reserve, passes the burn to `_burnRep`, and passes the payout to `_safeTransferRep`. Zero amounts skip the corresponding external operation. |
| `EscalationGameCalculations._computeWinningWithdrawal` and `getBindingCapitalAttoRep` | The initialized branch selects `ordinary`. It reads `B` as the median of the three outcome balances and `W` from the selected outcome. It passes the same stored thresholds used for reserve initialization. Ordinary claim consumption leaves these fields and the balances intact. |
| `EscalationGameDepositDelegate.burnReporterRep` and `transferReporterRep`, `EscalationGameRepCustody`, `QuestionLedger.burnEscalationWinnerHaircut` and its delegate | The payout amount goes to the depositor through reporter custody. The burn amount moves from reporter custody to the ledger for the active-game burn call. |

## Assumptions and proved arithmetic

The call correspondence applies to canonically wired, finalized ordinary
winning claims with a shared tuple `(B,W,A,T)` and ordered contiguous
coordinates in `[0,W]`. The source's deposit preview requires an open
game. The settlement paths above use the finalized balances and stored
thresholds. A proof about these reads assumes the ordinary lifecycle and
successful outer execution, including reserve and custody accounting,
authorization, transfer and burn. Arbitrary cut lists are mathematical
partitions of the interval. Contract callability still requires actual
stored deposit coordinates and valid unconsumed indexes.

`checkedOrdinary` is a checked arithmetic projection of the two prefix
calls and their difference. `InputsFit` bounds all four ABI input
coordinates. `PrefixFits` bounds the prefix coordinate, cap addition,
active budget and allocation products, gross addition, and active
haircut multiplication. `ordinary_checked_guards` proves that interval
and component subtractions do not underflow and that the divisors in
active branches are positive. Constant divisors are 2 and 5. All divisions
floor, and their quotients fit because their numerators fit. The prefix
helper's internal start is zero. `prefix_fits_of_le` proves that an
upper endpoint's bounds cover every earlier coordinate.
`checked_partition` proves success of the whole call and all pieces
from those bounds. `successful_partition` equivalently starts from
success of the whole checked call and proves that all pieces return
the same combined pair. The totals are mathematical sums.

The package proves the arithmetic of the manual projection. Bytecode
execution, state reachability, continuation and carried claims, reserve
funding, and token effects lie outside the theorem.

## Validation

From the repository root with Lean 4.28.0 and the repository's Bun and
Anvil dependencies:

```sh
python3 -B formal/solidcore/inv25/bind_source.py
lean formal/solidcore/inv25/Inv25.lean
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/escalationGame/reportingArithmetic.test.ts
```

The source binder matched 14 files. Lean checked the theorems and
boundary examples, with the axiom audit reporting only `propext` and
`Quot.sound`. All three existing reporting arithmetic fixtures
passed, including the payout and burn fixture at cap-adjacent cuts and
at thresholds below, equal to, and above the target.
