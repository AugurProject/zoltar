# INV-12 · Full choice at `6ec1efa967`

For ordinary coordinator accounting, let `C` and `K` be the source fork's
frozen cash and commitment. Let `b > 0` count distinct child keys that
received a committed choice from this source. If all source commitment
chooses, the unassigned cash `C − assignedCash` lies in `[0, b−1]` raw
units and hence is at most `b`. The neutral basket initialized by the
first committed recovery has that same value at its funding cut.

## Source projection

[INV-11 CashAllocation](../../inv11/CashAllocation/README.md) supplies the
verified writer census, deployment defaults and per-key allocation
induction. The focused replay checks the census again at this package's
pin. The first successful `_freeze` records the seal's cash return and
the capital ledger's frozen commitment read. The latter is the
checkpointed sum of active, current-retirement and next-retirement root
commitments. Later calls to `_freeze` preserve both. Each successful
`choose` uses the actual `position.commitment` returned by
`capitalLedger(source).exportChoice(msg.sender)` after settlement. The
import and the recorded-owner guard give positive exports and at most
one committed choice per source and owner.

The additional writer census covers `assignedCash`, `recoveryFunded`
and `neutralCash`. In `choose`, the source fork and prepared child row
supply the operands. The assignment adds
`new parentCash − previousCash` to that source's assigned word, where
`new parentCash = floor(C × new chosenCommitment / K)`. The other
coordinator paths preserve the assigned word. At recovery, the funding
arm writes the flag and stores `C − assignedCash` before the optional
withdrawal from settlement. Later recoveries skip this arm and change
separate consumption counters. Branch funding and recovery both debit the source universe’s
`availableForkCashAttoEth` balance in settlement. The coordinator computes
the basket from its own fields. A positive withdrawal can commit only if
the source settlement balance covers it.

[FullChoice.lean](FullChoice.lean) gives each writer cut its source effect.
`Frames.group` preserves execution order through nested successful
frames. `Frames.rollback` discards every writer and choice under the
reverted frame, including an inline freeze or funding store. The census
and the coordinator lock let nonwriter code contribute an identity cut.
In an ordinary call projection, a successful choice contributes its one
export only when its enclosing frames commit. A caller that catches a
failed call retains the identity effect of that failed call and can
continue with other calls.

`groupedDeltas` starts with an arbitrary prefix satisfying both running
sums and inducts over the next group. An on-source choice replaces one
summand in the cash sum by adding the exact delta. It also adds the
actual export to one commitment summand. Foreign choices frame these
two sums by local key separation. `fromDeploymentDeltas` supplies the
zero base case, yielding both identities at the cut from the same
history. CashAllocation then identifies each branch's final gross
amount as one floor on the sum of its committed exports.

`FullCoverage` is the literal full-choice antecedent, stated as
`sum(actual committed source exports) = K` in commitment units. In
`fullChoiceBound` it is used once, to replace the sum of branch weights
by `K` after the grouped induction has identified that sum with actual
exports. It never supplies a cash equality. Multiplying the derived sum
of branch cash by `K` and adding the branch remainders gives `C × K`.
The nonempty positive rows and full sum give `K > 0`. Each remainder
is less than `K`, so their sum is less than `K × b`. Dividing the
strict inequality gives `C − assignedCash < b`.

For `firstFundBound` the prefix ends immediately before the first
funding arm, after any inline freeze. The checked subtraction is valid
by the bound, and the funded value reads the same snapshot and assigned
word used in that prefix. `fundedPersists` carries the initialized amount
through the remainder of an enclosing successful frame and subsequent
calls. If the enclosing frame reverts, the entire funding effect is
erased. At a successful recovery the source's native deadline is already
reached, and at a successful choice it is strictly in the future. The
native fork time is written once per installed universe, so the fixed
source deadline and ordinary nondecreasing timestamps make the funding
prefix complete for that source's choices.

## Local identity and execution premises

- The projection follows one coordinator from construction, with every
  committed tracked writer in order. Canonical pool, Zoltar, capital
  ledgers and delegates, settlement and associated book supply the actual
  arguments and returns. In particular, the source associations for the
  frozen denominator and the export ledger must agree. Row identities
  use logical Solidity mapping keys throughout.
- `route` is the actual low-248-bit child key of the ABI-encoded source
  and outcome. `Routed` requires exactly that source choices hit the
  listed domain and foreign choices avoid it. The list is duplicate
  free, has positive length, and every listed row has positive chosen
  commitment. Together with the census these premises identify exactly
  the nonempty keyed rows for the source. If counting branches by native
  outcome, each participating source outcome must identify its own
  installed row and child ledger, and different participating outcomes
  must identify different keys. The prepared shortcut checks only
  `prepared` at that key. The calculation counts by key and needs no
  global hash injectivity. Physical EVM storage slot separation and
  preservation of packed neighbors are additional premises for a
  packed-storage instantiation.
- Success includes source readiness, native fork and deadline checks,
  preparation, typed export and import, backing and commitment additions,
  positive divisor, fitting floor, nonnegative delta and fitting
  assigned addition. Recovery success additionally includes any
  nonzero withdrawal, live question and rights checks, share
  consumption, recording, payout, lock exit and outer commit. The proof
  establishes the local subtraction bound at full choice and leaves
  the external success conditions as execution premises. Full coverage
  is evaluated at the same prefix and uses the frozen source commitment
  as its denominator.
- Trusted Solidity source semantics here are the zero defaults, logical
  field and account separation, typed return transport, checked
  arithmetic, the pinned `mulDiv` floor on successful inputs,
  `nonReentrant` lock behavior and atomic rollback at each frame.
  Source inspection and the pinned solc AST checks justify the
  projection into the Lean cuts. Lean checks the induction and
  inequalities over those cuts. There is no verified arbitrary EVM
  trace refinement in this package.

## Partial-choice clause

The published [PartialChoiceExecution Anvil evidence](../PartialChoiceExecution/README.md)
supplies the existential case. It observes one positive branch,
`C = 10 × 10¹⁸`, `K = 400 × 10¹⁸`, an actual export of
`200 × 10¹⁸` and the other owner's unchosen `200 × 10¹⁸`.
The only branch floor has zero remainder. The first committed recovery
funds and pays `5 × 10¹⁸` raw collateral units, exceeding `b−1 = 0`
and `b = 1`. Its published `observedPartialExceeds` theorem checks
arithmetic on the observed getters and payout. The deployment inputs
checked by that replay agree between the observation baseline and this
pin. This uses the existing execution evidence and its Anvil,
compiler-artifact and decoding trust assumptions.

## Focused replay

Use Lean 4.36.0 and native solc `0.8.35+commit.47b9dedd` from the
repository root.

```sh
python3 -IB formal/solidcore/inv12/FullChoice/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay audits the pinned catalogue and published inputs, replays the
INV-11 census and axiom checks, checks the added writers and ordered
operands at this pin, and kernel-checks FullChoice in scratch space
with warnings as errors and exact recursive axiom sets. It uses no
historical execution suite or Anvil rerun.
