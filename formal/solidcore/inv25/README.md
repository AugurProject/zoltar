# INV-25 — Partitioned ordinary payouts

At main `4e35331bccf864d51559617cd82986ab517b20bc`, a successful ordinary
winning withdrawal over `[a,b]` pays the difference between the cumulative
payouts at `b` and `a` and burns the difference between the cumulative burns.
`Inv25.split` proves both identities for a cut anywhere in that interval.
`Inv25.partition_totals` proves the pair of identities for any finite
contiguous ordered partition, including repeated cuts. `Inv25.whole`
specializes the unsplit withdrawal to the prefix starting at zero.

## Cumulative curves

The curves use fixed binding capital `B` and winning balance `W`.

- `C = B + floor(B / 2)` and `E = min(W, C)`.
- `R = floor(3B / 5)` and `D = floor(2B / 5)`.
- When `E > 0`, payout at coordinate `x` is
  `x + floor(min(x, C) * R / E)` and cumulative burn is
  `floor(min(x, C) * D / E)`. When `E = 0`, payout is `x`
  and cumulative burn is zero.

`allocated_prefix` derives those curves by passing `(x,x)` to the
allocated helper. The allocated helper's interval start becomes zero, so
its eligible quantity is `min(x,C)`. `ordinary_interval` then uses
the verifier's two prefix calls to derive the interval difference.

Clamping the coordinate, multiplying by either budget, and dividing by the fixed eligible principal preserve order. Both endpoint subtractions are exact and telescope independently. With `B = 5` and `W = 19`, the reward window ends at 7. The interval `[6,7]` pays 2 and burns 1. The interval `[8,9]` pays 1 and burns 0. Splitting `[0,19]` at 6, 7 and 8 gives the same payout of 22 and burn of 2 as the whole interval.

## Source correspondence

The binder checks the exact Solidity bytes used by this manual projection.
The original source pin and validation record are in the published
proof commit `431e46e76ad387a3ecc80809e7b5ca7a5402bf89`.

The wallet deposit edge `EscalationGame.recordDepositFromQuestionLedger`
and the local withdrawal edge `EscalationGameSettlement.claimLocalDeposit(uint256,BinaryOutcome)`
both resolve `onlyQuestionLedger` to the inherited modifier on
`EscalationGameState`. Its first statement requires
`msg.sender == address(questionLedger)`, using the game's immutable ledger
set at construction. The only body placeholder follows that check. A
different caller reverts before the deposit delegate call or any withdrawal
settlement, consumption, burn, or transfer. The ledger invokes these game
edges from the wallet deposit delegatecall and the local withdrawal loop,
respectively. The carried overload shares the guard and is outside this
proof's claim correspondence.

| Solidity path | Correspondence |
| --- | --- |
| `EscalationGameMath.computeOrdinaryWinningWithdrawal`, `computeAllocatedWinningWithdrawal`, `EscalationGameTypes.sol`, `Constants.sol` | `ordinary` subtracts `amount` from the cumulative coordinate, evaluates the allocated helper twice, and subtracts each component independently. `allocated` implements the eligible deposit clamp, the zero-principal branch, both inner budget floors, and both allocation floors. |
| `EscalationGameFactory`, `EscalationGameState`, `EscalationGame` | The factory supplies the game delegate wiring; the payout helpers are internal library functions of `EscalationGameMath`. Game initialization sets the non-decision threshold. |
| `EscalationGame.previewDepositOnOutcome`, `EscalationGameMath.computeAcceptedDepositAmount`, `EscalationGameDepositDelegate.recordDeposit` and `_appendDeposit` | The preview returns the accepted amount and old balance plus that amount, including recomputation after a tie trim. Deposit recording saves the same amount and cumulative coordinate in the node, and updates the balance. The wallet route through `QuestionLedger.depositWalletRepToEscalationGame` passes the previewed pair via `recordDepositFromQuestionLedger`. |
| `EscalationGameSettlement.settleOrdinaryGame` and `EscalationGameDepositDelegate.settleOrdinaryGame` | The delegate requires no fork continuation and no non-decision. On first settlement it requires a final resolution, evaluates `computeOrdinaryWinningWithdrawal` on `(W,W)`, reserves payout plus burn, checks custody funding, and marks ordinary settlement initialized. The sweep also enters this delegate path. Surplus retirement is a separate burn. |
| `QuestionLedger.withdrawFromEscalationGame`, `EscalationGameSettlement.claimLocalDeposit(uint256,BinaryOutcome)` and `_claimDepositForWinning`, `EscalationGameCarry._consumeLocalDeposit` | The ledger routes the local index to the game. The ordinary branch settles before the winning claim. Consumption returns the stored node pair, marks the index consumed, and debits unresolved principal. The winning claim debits payout plus burn from the reserve and, through `_releaseLocalEscrow`, the original principal from global logical escrow, passes the burn to `_burnRep`, and passes the payout to `_transferRep`. A zero burn skips the burn call. |
| `EscalationGameCalculations._computeWinningWithdrawal` and `getBindingCapitalAttoRep` | The initialized branch selects `ordinary`. It reads `B` as the median of the three outcome balances and `W` from the selected outcome. Reserve initialization uses the same balances. Ordinary claim consumption preserves them. |
| `EscalationGameState._burnRep` and `_transferRep`, `EscalationGameRepCustody`, `QuestionLedger.burnEscalationWinnerHaircut` | The payout amount goes to the depositor through reporter custody. The burn amount moves from reporter custody to the ledger for the active-game burn call. |

## Assumptions and proved arithmetic

The call correspondence applies to canonically wired, finalized ordinary
winning claims with a shared tuple `(B,W)` and ordered contiguous
coordinates in `[0,W]`. The source's deposit preview requires an open
game. The settlement paths above use the finalized balances. A proof about these reads assumes the ordinary lifecycle and
successful outer execution, including reserve and custody accounting,
authorization, transfer and burn. Arbitrary cut lists are mathematical
partitions of the interval. Contract callability still requires actual
stored deposit coordinates and valid unconsumed indexes.

`checkedOrdinary` is a checked arithmetic projection of the two prefix
calls and their difference. `InputsFit` bounds the binding capital and winning balance. `PrefixFits` bounds the prefix coordinate, cap addition,
active budget and allocation products, and payout addition. `ordinary_checked_guards` proves that interval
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

From the repository root with Lean 4.36.0:

```sh
python3 -B formal/solidcore/inv25/bind_source.py
lean formal/solidcore/inv25/Inv25.lean
```

The source binder matched 13 files at main `4e35331bcc`. Lean checked the theorems and
boundary examples, with the axiom audit reporting only `propext` and
`Quot.sound`. The earlier modifier rebind at `a6fa932901` used native solc 0.8.35 to resolve the inherited ledger guard. Revision `dfde6bb065` removed the threshold-dependent payout multiplier. Main moved the payout helpers from the proof verifier into the internal `EscalationGameMath` library without changing their bodies; the proof follows the four-argument helper and its two prefix calls.
