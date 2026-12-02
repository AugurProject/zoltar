# INV-03 maximum removable fee units

[Current.lean](Current.lean) certifies the result of the generated
`InvariantMathHarness.feeBudget` call at a fixed book price. Write `q` for
question units, `supply` for outcome share supply, `rate` for the minimum
exchange rate, `cash` for raw book cash, `carry` for scaled fee remainder,
and `total` for total book units. The certificate assumes natural-number
inputs, `supply < 2²⁵⁶`, `rate ≤ 10¹⁸`, `q, cash, total < 2¹²⁸`,
`total > 0`, and `carry < cash × 10⁹`. The latter gives positive
`net = cash × 10⁹ − carry` and makes the subtraction exact.

The raw backing of weight `w` is
`V(w) = floor(w × net / (total × 10⁹))`. The minimum cash backing is
`F = ceil(supply × rate / 10¹⁸)`. For any removal `r ≤ q`, the quotient
inequalities give
`F ≤ V(q − r)` exactly when
`ceil(F × (total × 10⁹) / net) ≤ q − r`.
The helper returns zero when `V(q) < F`. Otherwise the rounded-up reserve
fits within `q` and the helper returns `b = q − reserve`. The certificate
proves that removing `b` preserves the floor, every `r ≤ q` preserves it
exactly when `r ≤ b`, and removing `b + 1` breaks it when `b < q`.
A zero floor permits removing all `q` units.

`Inv03.Current.quote` uses [the published maximum-removal theorem](../Inv03Proved.lean)
when `q ≤ total`. For `q > total` it uses the same checked execution and
maximality lemmas with the bound `V(q) ≤ q × cash < 2²⁵⁶`. This bound
uses `total ≥ 1` and `net ≤ cash × 10⁹`. The modeled result is a returned
word in the historical SolidCore checked-call semantics. The Lean check
rebuilds the local import closure from source and audits the transitive
axioms of the published and current theorems. It uses the shared SolidCore
and Mathlib build, the Lean kernel, and the proof's allowlisted native
reduction and compiler trust.

## Source correspondence

The source check pins the current [catalogue](../../../../docs/reference/invariants.html#inv-03)
and inspected Solidity files at `7afede4e2099acd91ed1036bf369a5fd68e8fac3`.
It compares the current harness and OpenZeppelin `Math`, `Panic` and
`SafeCast` bytes to the model input revision `38f48af05b`. The settlement
library has changed outside the relevant declarations. Using solc AST
source ranges, the check compares the library imports and pragma and the
`SCALE`, `LIMIT`, `feeBudget`, `netCash`, and `rawValue` declarations
in library scope. The historical harness forwards the five arithmetic
arguments directly. The Lean model digests bind the generated settlement
model and its separate trading-math proof dependency. This correspondence
relies on the pinned frontend and model faithfully representing the
matching arithmetic source. It supplies no Solidity-to-EVM equivalence
proof or production getter execution proof.

| Theorem input | Source in `scaledAvailableFeeBudget(bookId, questionId)` |
| --- | --- |
| `q` | `state.units` from `scaledQuestion`, after fee materialization |
| `supply` | `state.outcomeSupplyAttoShares` from the same question state |
| `rate` | `minimumOutcomeExchangeRate`, bounded by the pricing constructor |
| `cash` | `book.cashAttoEth` from the requested book |
| `carry` | `feeRemainders[bookId]`, read by `_netCash` |
| `total` | `book.units` from the requested book |

The getter discards the frozen-book ID returned by `scaledQuestion`.
Its pricing operands remain those of the requested book even when
`scaledQuestion` reports a frozen claim. The proof therefore needs a
bound on the question's own weight and does not require that weight to be
included in the quoted total. The cash cap is checked by `netCash`, and
the Solidity type supplies the share-supply word bound. Getting to the
arithmetic call requires successful book lookup, question materialization
and checked net-cash subtraction. Applying the theorem also requires the
question and total unit caps and positive net and total. Those are per-call
premises here. The helper's zero-net and zero-total branches are visible
in source and outside the positive-price certificate. The certificate
concerns the fixed quoted price and leaves book reachability and subsequent
state changes open.
[Getter](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol) ·
[Pricing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol)

## Reproduce

From the repository root, use Python 3.10+ and native solc 0.8.35. In a
shallow checkout, fetch the model input revision if it is missing.

```sh
rev=38f48af05b523d5a243ad3d989e5c9ea49d6df85
git cat-file -e "$rev^{commit}" 2>/dev/null || git fetch --depth=1 origin "$rev"
python3 -B formal/solidcore/inv03/Current/check_sources.py --solc solc-0.8.35
```

Follow [INV-06's shared Lean setup](../../inv06/Current/README.md#prepare-the-lean-environment)
for the patched SolidCore build and Lean 4.28.0. With that setup and
Forge 1.5.1, generate the same two pinned models in fresh external paths.
The focused generator uses the historical source tree and verifies both
model digests.

```sh
model_checkout=/absolute/path/to/zoltar-model-input
models=/absolute/path/to/inv03-models
git worktree add --detach "$model_checkout" "$rev"
python3 -B formal/solidcore/inv06/Current/generate_models.py \
  "$model_checkout" "$sc" "$models" --forge forge --solc solc-0.8.35
python3 -B formal/solidcore/inv03/Current/check_lean.py "$models" --lean "$lean"
```

The check compiles the proof in a temporary directory. The source check
reads the worktree and historical Git blobs and requests ASTs in memory.
