# INV-13 partial recovery across questions

At main `4e35331bccf864d51559617cd82986ab517b20bc`, let
`xᵢ` be the total accepted complete-set shares of question `i` in one
source universe of one coordinator. From zero recovered shares and units,
for a fixed snapshot with neutral cash `N`, total scaled units `U > 0`,
and question weights `uᵢ` and supplies `sᵢ > 0`, the result is

```text
recovered units = Σᵢ floor(uᵢ × xᵢ / sᵢ)
cash paid       = floor(N × recovered units / U)
```

[FiniteClaims.lean](FiniteClaims.lean) proves both identities for every prefix
of every finite claim sequence. One claim changes one question coordinate.
Its unit increment is the difference of the rounded contribution at the
new and old coordinates. Its cash increment is the difference of the rounded
cash at the new and old aggregate unit counts. Both differences telescope.
[PublicRecovery.lean](PublicRecovery.lean) proves the formula for projected
successful calls and proves equal aggregate payout for any two successful
traces with the same accepted share totals per question. That covers
reordering and splitting even when callers and claim counts differ.
Eligibility of a proposed reordered or split trace is a separate premise.

The checked examples distinguish both rounding layers. With two unit-weight
questions and one cash unit for the basket, the second claim receives that
unit in either order. The question paid changes with the order. For a
question with weight 1 and supply 2, two claims of size 1 recover the same
amount as a single claim of size 2. Quoting each size-1 claim independently
from zero would lose that payout. With two such questions and one share
claimed from each, the sum of their rounded unit contributions is zero
even though their combined fractional weight is one.

## Source correspondence

- `SecurityPoolForkCoordinator.recoverUnchosenCash` is the public entry.
  It freezes the source if needed and checks that the choice window is
  closed. `_freeze` captures the settlement cash and scaled units from
  `SecurityPoolSettlement.sealUniverse` at the source's fork clock.
  `choose` can add to `assignedCash` only before the choice deadline.
  The coordinator computes that deadline as the later of the native fork
  time and the branch clock's wall anchor, plus the choice window, and
  both entry points require the branch clock to be ready. The wall anchor
  is written only before the clock becomes ready, so the deadline is
  fixed once either entry point can run.
  `_recoveryQuestion` initializes `neutralCash = cash - assignedCash`
  once and withdraws that amount to the coordinator. This funding transfer
  is separate from the claimant's payout.
- `_recoveryQuestion` reads `scaledQuestion` under the source settlement
  book ID. `hasLiveForkRecoveryRight` requires positive outcome supply,
  no frozen-book claim, and the live-at-cutoff finality predicate. The
  sealed book uses its recorded cutoff. Its active mutators require an
  unsealed book. The scaled read materializes fees using the book's clock.
  The fixed-snapshot premise uses the resulting scaled units and supply,
  with the same book and question identity on each projected call.
- The coordinator resolves the question ledger at the source and consumes
  the caller's complete sets through its ShareToken. ShareToken checks the
  canonical forked security-pool source, the live right and coordinator
  authority, a positive amount, and an unspent right of the requested size
  in every outcome. The accepted amount is the input `shares`. The
  token's holder-specific cumulative return is ignored. The model's
  question coordinate is the coordinator's
  `recoveredQuestionShares[source][questionId]`, across holders.
- `_recordRecovery` adds shares with a checked addition and enforces the
  source-supply cap. It computes the unit delta, calls
  `cumulativeShare` on the cash basket when `fork.units != 0`, and
  advances `fork.recoveredUnits`. The external wrapper sends and returns
  that one cash result, also recorded in `NeutralCashRecovered`.
  `Collateral.send` skips zero and checks both token balance deltas
  on a nonzero send. The Lean paid accumulator is the sum of these
  successful claim amounts and has no corresponding storage slot.
  The zero-total branch leaves the named cash return at zero and lies
  outside the stated quotient domain. A zero-weight eligible question
  under positive total may advance its shares with zero payout.

## Word bounds and residual proof boundary

[WordBounds.lean](WordBounds.lean) models the checked helper at the
full-precision quotient boundary. The reconstructed call arguments and
each quotient fit a `uint256` on successful calls. The inner bound follows
from the supply cap and monotonicity of division. The outer addition and
quotient also require word fit. The coordinator has no explicit
`nextRecoveredUnits <= U` check. If eligible weights sum to at most
`U`, the Lean budget lemma derives that sufficient bound from the
invariant and per-question supply caps, giving both outer word fits.
The theorem for committed calls uses the checked helper results and
does not require a separate snapshot-wide weight-budget premise. The
product inside either quotient can exceed 256 bits.

The AST check verifies the public sequence, the two helper calls, their
arguments and checked storage update, and the declaration of each
three-argument `Math.mulDiv` operand. It pins the imported Solidity to
the stated Git baseline. This is a source audit plus a Lean proof of the
checked arithmetic and projected trace. The residual correspondence is
to derive that projection from arbitrary Solidity or EVM traces,
including dispatch to the canonical contracts, storage framing and
persistence of snapshot reads across interleavings, transaction rollback,
and token execution. The imported floor library's full-precision
semantics are used at their specification boundary. The checker verifies
which implementation is called and pins its source, without replaying the
prior assembly interpreter proof. The result is conditional on successful
claims at the fixed snapshot and makes no liveness or reachability claim.

## Reproduce

From the checkout run:

```sh
python3 formal/solidcore/inv13/check.py
```

Use Lean 4.36.0 and native solc 0.8.39 on PATH, or set `LEAN` and `SOLC`
to their executable paths. Without native solc the checker uses Node and
the checkout's pinned `solidity/node_modules/solc`. It compiles the typed
AST directly from source and rebuilds all proof modules in a temporary
directory using only Lean's standard library. The old scratch files and
their compiled artifacts are unnecessary. The finite induction and
projection were adapted from the checked scratch work at `8614a44591`.
The earlier premium recovery leg is absent from the current public path.

The existing fixture runs cover split floor-backed recovery, transferred
complete-set rights, time and finality rejection, replay rejection, and
recovery in a multi-question source across forks. The second-fork auction
fixture exercises two eligible origin questions and excludes an ineligible
one in the child. These fixtures exercise real entry points and token
effects. The arbitrary same-vector order and split claim is supplied by
Lean, with concrete rounding examples checked there.
