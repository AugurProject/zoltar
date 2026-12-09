# INV-06 immediate redemption

This replay proves the INV-06 clause as recorded in the catalogue at the
published baseline `df8c953f8482dd5759b9e74a014391c3b295c633`. The catalogue
has since revised the clause. This replay does not establish the revised
clause; that coverage is tracked separately.

The baseline clause compares two conversions. Given book cash `cash`, total
units `units`, fee remainder `carry`, and deposit `C`, call
`mintUnits(C, units, cash × 10⁹ − carry)`. If it returns `added`, call
`cashForUnits(cash + C, units + added, carry, added)`. The funded result is
`C` or `C − 1` raw units. For `C = 0` it is zero. Starting from the empty
book `(0, 0, 0)`, the mint issues `C × 10⁹` and the burn returns exactly `C`.
[Catalogue entry](../../../../docs/reference/invariants.html#inv-06)

## Lean certificate

[Boundary.lean](Boundary.lean) instantiates the published
`Inv06.immediateRedemption` and `Inv06.firstRedemption` against the pinned
generated models. It expresses the loss case as `paid + 1 = C`, so it entails
a zero payout at zero deposit without relying on saturated subtraction. The
published `fundedRedemption` composes the successful
`Inv05.mint` call with `Inv06.publicRedeem`. The latter proves the generated
return for any burn at most the total units and any carry at most scaled cash.
The generated call bindings and execution use SolidCore's typed source
semantics, its checked-call runtime and fuel 50,000.
[Published proof](../Inv06Proved.lean)

The cap premises are `cash + C < 2¹²⁸` and `units + added < 2¹²⁸`. A
nonempty input book requires positive units and `carry < cash × 10⁹`, giving
positive net cash and a defined subtraction. The empty branch requires all
three pre-mint inputs to be zero. The first-mint result separately assumes
`C < 2¹²⁸` and `C × 10⁹ < 2¹²⁸`. The successful mint premise matters
because the helper can reject a purchase below unit precision. Both calls
use the same modeled state and the redemption uses the original carry and
exactly the newly purchased units.

Cache preparation follows the imports of `Inv06Proved` and builds its
repository proof dependencies in import order. It reads their sources from
`df8c953f8482dd5759b9e74a014391c3b295c633`, with the public
`Inv03Expressions.mulWord` from `1e43390f350cbf51a19cb5f1ca16e3d922c1a4ef`.
`Inv27Generated` supplies the settlement harness and `Inv32Generated`
supplies an imported arithmetic proof dependency. Both are historical model
inputs pinned by SHA-256 in the INV-39 model manifest at `38f48af05b`.
The cache retains the staged sources and compiled imports. It retains
`Inv06Proved.lean` for source verification.

The check verifies the cached sources, recompiles both generated models and
compares their proof objects byte for byte with the cache. It then
recompiles the published `Inv06Proved` module and the boundary certificate,
which audits the transitive axioms of the boundary, funded result and public
redemption against the published allowlist. The check uses the cached
objects for the supporting proof imports. The source checks authenticate
the companion sources. Cache preparation establishes the provenance of the
supporting objects by compiling those sources. The shared SolidCore and
Mathlib build, Lean kernel, and allowlisted native reduction and compiler
trust remain assumptions.

## Source correspondence and execution

The Solidity checker verifies the exact baseline catalogue clause, read from Git at `df8c953`, and uses
solc AST ranges to compare the matching historical and current settlement
declarations in their respective library scopes. It checks `SCALE`, `LIMIT`,
`mintUnits`, `cashForUnits`, `netCash`, `rawValue`, and the library's
imports. It checks the full harness and OpenZeppelin `Math`, `Panic` and
`SafeCast` files byte for byte. `rawValue` uses OpenZeppelin floor rounding
with denominator `units × 10⁹` on a partial burn. The zero and whole-book
burns take their explicit branches. The wider harness import graph has
changed, including unrelated declarations in the settlement and trading
libraries. The source bridge relies on the preserved declarations and
dependencies having the same Solidity semantics and on the published
generator and model representing them faithfully. The checker neither
regenerates a current Lean model nor proves Solidity-to-EVM equivalence.

The production mint quote passes the book's total units and scaled net cash
through `SecurityPoolSettlementPricing._mintUnits`. Its cash and unit
guards use `AMOUNT_BOUND = 1 << 128` and correspond to the two post-mint
cap premises for the quoted purchase. Those guards and the empty or
positive-net assumptions are applied at the conversion boundary. There is
no reachability claim about every live book or a proof that a user
transaction preserves the hypothetical post-mint tuple. Share rounding can
credit fewer units than the quote purchased. Fees, carry updates and
escrow, changes in composition, token transfers and acquired rights are
outside this certificate.
[Production mint quote](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol)

Six direct current harness fixtures cover a funded exact return, a one-unit
loss with positive carry, a funded zero deposit, a positive first mint
followed by a whole-book burn, an empty zero deposit, and a funded round trip
that exercises full-width `mulDiv` products larger than 256 bits. These are
sampled EVM executions of the two selectors.

## Reproduce

Run the following from the Zoltar checkout. The first revision supplies the
published Solidity and Lean proofs, the second supplies the supporting
`Inv03Expressions` module, and the third supplies the model-generation inputs.
In a shallow checkout fetch each missing tree from the repository remote.

```sh
for rev in df8c953f8482dd5759b9e74a014391c3b295c633 \
           1e43390f350cbf51a19cb5f1ca16e3d922c1a4ef \
           38f48af05b523d5a243ad3d989e5c9ea49d6df85; do
  git cat-file -e "$rev^{commit}" 2>/dev/null || git fetch --depth=1 origin "$rev" || exit 1
done
```

With native solc 0.8.35, Anvil and Python 3.10+, check the conversions:

```sh
python3 -B formal/solidcore/inv06/Current/check.py --solc solc-0.8.35 --anvil anvil
```

### Prepare the Lean environment

Use Python 3.10+ and a shared, pinned SolidCore checkout with Lean 4.36.0.
The compiler revision is `e35dfa436c3855f16a9ed15d251ec5c640dd4399`.
Reuse a build exposing `SolidCore.Solidity.Checked`, `Mathlib.Data.BitVec`
and `Mathlib.Tactic.Ring`. To prepare those modules, build the compiler in an external directory.

```sh
sc=/absolute/path/to/solidity-lean
git clone https://github.com/DarkFlorist/solidity-lean.git "$sc"
git -C "$sc" checkout --detach e35dfa436c3855f16a9ed15d251ec5c640dd4399
(cd "$sc" && lake build +SolidCore.Solidity.Checked:olean +Mathlib.Data.BitVec:olean +Mathlib.Tactic.Ring:olean)
```

From the Zoltar checkout, export the absolute library search path and resolve
the Lean binary through that shared Lake environment.

```sh
sc=/absolute/path/to/solidity-lean
export LEAN_PATH="$(cd "$sc" && lake env printenv LEAN_PATH)"
lean="$(cd "$sc" && lake env lean --print-prefix)/bin/lean"
```

### Generate or supply the two model sources

With Forge 1.5.1 and native solc 0.8.35, run the focused generator from the
Zoltar repository root. Use fresh paths for the model checkout and output.

```sh
model_checkout=/absolute/path/to/zoltar-model-input
models=/absolute/path/to/inv06-models
git worktree add --detach "$model_checkout" 38f48af05b523d5a243ad3d989e5c9ea49d6df85
python3 -B formal/solidcore/inv06/Current/generate_models.py \
  "$model_checkout" "$sc" "$models" --forge forge --solc solc-0.8.35
```

The generator flattens only `InvariantMathHarness` and
`TwoWayConstantProductMathHarness`, uses the pinned frontend and namespaces,
and verifies the output digests. You can also supply the two files from a
retained historical `check_contracts.py --models` output. Use these paths within
its model directory.

- `contracts/test/statoblast/InvariantMathHarness.sol/InvariantMathHarness.lean`
- `contracts/trading/test/TwoWayConstantProductMathHarness.sol/TwoWayConstantProductMathHarness.lean`

### Build and check the cache

Choose a fresh cache path. Pass the settlement model first and the trading
math model second.

```sh
cache=/absolute/path/to/inv06-proof-cache
python3 -B formal/solidcore/inv06/Current/check_lean.py "$cache" --lean "$lean" \
  --prepare-from "$models/Inv27Generated.lean" "$models/Inv32Generated.lean"
python3 -B formal/solidcore/inv06/Current/check_lean.py "$cache" --lean "$lean"
```

Preparation moves the cache into its final location after all imports compile.
Keep the directory to repeat the second command with the same shared Lean
environment. The check compiles four modules in a temporary directory.
A failed preparation can be retried at the same cache path. To rebuild an
existing cache, choose a fresh path.
