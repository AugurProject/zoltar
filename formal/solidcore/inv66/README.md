# INV-66 · Question attoshare value on issuance and redemption

The proof targets [the current invariant](../../../docs/reference/invariants.html#inv-66)
at main `4e35331bccf864d51559617cd82986ab517b20bc`. The catalog and the settlement
import closure in the worktree match that pin byte for byte. The catalog now names
the purchased weight `purchasedUnits`, after INV-05. The results call it `a`.

## Results

All claim weights below use the internal integer units returned by
`scaledQuestion`. The public views and redemption event can round those
weights when they display them in whole units.

| Path | Checked property |
| --- | --- |
| Mint into existing supply | With question weight `Q > 0`, supply `T > 0`, and purchased weight `a`, the quote returns `s = floor(aT/Q)` and credits `c = ceil(sQ/T) ≤ a`. The ratio gain is `(cT - sQ)/(T(T+s))`, in `[0, 1/(T+s))`. It is zero exactly when `sQ % T == 0`. |
| Mint into zero supply | The quote requires `Q = 0`. It returns one attoshare per raw cash unit paid and credits all `a`. An empty book prices `a` at deposit times `UNIT_SCALE`; a nonempty book uses its pre-mint net cash index. There is no old per-attoshare ratio when `T = 0`. |
| Partial redemption | Burning `0 < b < T` burns exactly `floor(Qb/T)` scaled units. The gain for remaining shares is `(Qb % T)/(T(T-b))`, in `[0, 1/(T-b))`. It is zero exactly on exact division. The last question burn consumes all `Q`. |
| Mint residual | For a nonempty book the whole deposit in scaled cash splits into credited value `ceil(cN/W)` and dust, where `N` is pre-mint net scaled cash and `W` is pre-mint book weight. The purchased-unit cap proves the subtraction is safe. Adding the deposit before carrying makes it possible to escrow dust larger than the cash previously held. Post-mint net backing is exactly `N + ceil(cN/W)`. The empty-book branch passes zero dust. |
| Funded active redemption | Below the last book unit, there is a scaled redemption value `v = floor(burned × N/W)`. Raw payout is `floor(v/UNIT_SCALE)` and `v % UNIT_SCALE` joins carry. Payout and escrow are covered by prior cash, and net backing falls by exactly `v`. The theorem applies to a funded reserve for a mature question when the reservation releases less than all backing weight as well. |
| Runoff and finalized redemption | A non-last runoff release skips carry. A frozen withdrawal uses a zero remainder and the frozen cash and weight, with the same floored cash payout in the non-last branch. In both paths the new fraction remains in the relevant backing. The last active book release pays the remaining cash and clears the remainder. The frozen helper returns zero first for a zero-unit burn, otherwise a full frozen burn pays all frozen cash. |

For a carry call, if `R` is the old remainder and `d` is dust,
`R + d = moved × UNIT_SCALE + next` with `next < UNIT_SCALE`.
The actual writes transfer `moved` raw units from book cash to fee
escrow. Together these writes and the remainder exclude all `d` from
net backing. This also covers dust of more than one raw unit.

## Source correspondence and proof boundary

- `SettlementBook.mint` checkpoints fees, calls
  `SettlementPricing._quoteMint`, computes dust against the old book,
  then writes the quoted credit into both question and book weight.
  `_quoteMint` reads `scaledQuestion` and uses
  `SettlementPricing._mintUnits → SettlementMath.mintUnits`.
- `SettlementBook.redeem` reads the materialized question, optionally
  reserves it with `_finalizeQuestion → _reserveClaim → _releaseUnits`,
  then computes the same scaled burn with
  `SettlementMath.unitsForRedeemedShares` on both branches. Active
  releases go through `_releaseUnits → SettlementMath.scaledValue`.
  Frozen releases call `SettlementMath.cashForUnits`.
- `SettlementPricing._carryDust → _escrowFees` writes the quotient to
  the cash and escrow balances and the remainder to `feeRemainders`.
  `SettlementBook._storeQuestion` delegates to the writer installed at
  construction, which stores the supplied question state at the new
  question root.

The source checker uses the pinned catalog and import closure, Solidity
0.8.39's typed AST, ordered source clauses and resolved call references.
The script extracts `UNIT_SCALE` from the linked library. Lean proves
the natural-number projection of those source expressions. This is a
source correspondence with a checked arithmetic proof. It leaves a
bytecode derivation and a proof of OpenZeppelin's 512-bit `mulDiv` floor
implementation open. The projection uses its floor specification on
successful calls and checks the ceiling overload's nonzero-remainder
correction against source.

Each step starts with the fee-materialized question and book used by
the operation. Fee accrual can independently change the ratio before
that boundary. The model assumes successful Solidity operations with
valid denominators and representable operands, canonical question
weight bounded by its backing weight, and a backed incoming remainder
`R ≤ cash × UNIT_SCALE`. Authentication, cast and arithmetic bounds,
fee checkpoint correctness, reachability of the accounting
assumptions, the funding predicate's derivation, actual collateral
transfers, and fee collection by Services are outside the arithmetic
proof. Frozen payout coverage starts with the selected frozen balance.
No separate claim about fee-principal growth or multi-transaction
profitability is made here.

## Checks

The checker expects `lean` (4.36.0) and `solc-0.8.39` (native Solidity
0.8.39+commit.ce47f2c8) on PATH. If your compiler is installed as
`solc`, run this command from the repository root.

```sh
SOLC_039=solc bash formal/solidcore/inv66/check.sh
```

The check uses scratch output outside the checkout and audits all
public theorems for Lean's standard axioms only. It has no dependency
on earlier proof packages.

Compiled Anvil fixtures used the current contract artifacts:

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --preload ./bun-test-setup.ts \
  solidity/ts/tests/auditQuestionShareInflation.test.ts \
  solidity/ts/tests/auditSettlementBookFuzz.test.ts \
  solidity/ts/tests/statoblast/securityPoolSettlementBook.test.ts \
  --test-name-pattern 'question share value inflation|settlement book ETH accounting|fractional redemption carries|quotes the first partial final redemption|last redemption pays|partial burns of nearly exhausted'
```

The ten selected cases cover fresh entry, repeated issue/redeem,
whole raw escrow, an eager reference model for mixed lifecycles,
fractional active redemption, runoff, and frozen residuals. The
filtered cases in the settlement-book suite exercise other boundaries,
including fee schedules, forks, persistent maps and access control.
