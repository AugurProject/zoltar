# INV-46 — Funding target through runoff

Source baseline: main `4e35331bccf864d51559617cd82986ab517b20bc`.

> Forking an underfunded settlement book with live units preserves its funding
> target. Repeated partial or zero funding cannot lower the amount required for
> those same liabilities. A book with unchanged units is still in runoff at one
> raw unit below the target and is funded at equality.

The binding reads the title and required property of the unique
`details#inv-46` entry in `docs/reference/invariants.html`. It normalizes
whitespace and decodes HTML entities. Other entries and metadata can change
independently, including INV-46's evidence and enforcement status.

## Reproduce

Use Python 3.10+, Lean 4.36.0 and native solc
0.8.39+commit.ce47f2c8. The repository's generated artifacts must be available.
The checker also needs the audited commit in the local Git object database.
In a shallow checkout, fetch that commit if the preflight cannot find it.
Run these commands from the repository root.

```sh
baseline=4e35331bccf864d51559617cd82986ab517b20bc
git cat-file -e "$baseline^{commit}" 2>/dev/null || git fetch --depth=1 origin "$baseline"
git cat-file -e "$baseline^{commit}"
test -d node_modules || bun install --frozen-lockfile
bun run ensure-contract-artifacts
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv46/check.sh
```

With the tools on PATH as `lean` and `solc-0.8.39`, the environment
overrides are optional. The checker reads the current checkout and uses the
baseline only to check the Solidity import closure's Git blob identities.
It recompiles the current sources with the main optimizer, IR, EVM and
metadata settings. It compares creation bytecode, runtime bytecode, immutable
references and ABI for the settlement book, writer, security pool (which creates
the book clone), settlement engine, fork coordinator and services module with `Contracts.json` and checks
that the generated TypeScript fixtures match the latter's ABI and EVM outputs.
It also checks the relevant solc AST statement spans and extracts the unit
scale and initial ratio into a generated Lean module. Compilation and the
Lean build use scratch space. There are no Mathlib or other invariant
dependencies.

The runner checks the Lean examples and requires an axiom report for each of
`catalogue`, `runoff_fork`, `snapshot_start`, `one_below` and
`reachable_valid`. Only Lean's `propext`, `Classical.choice` and
`Quot.sound` are allowed. The claim-binding tests cover exact text, unrelated
edits, changed claim wording, and duplicate anchors.

For the executing-contract tests, run the following after ensuring artifacts:

```sh
export PATH="$PWD/node_modules/.bin:$PATH"
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  solidity/ts/tests/statoblast/securityPoolSettlementBook.test.ts \
  solidity/ts/tests/statoblast/securityPoolSettlement.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'different choices split cash|cash-rounded baskets|a later fork migrates' \
  solidity/ts/tests/statoblast/securityPoolForkCoordinator.test.ts
```

## Source correspondence

- **Creation and sealing.** The settlement constructor registers the origin
  with `createBook`. Checked ID increment gives a fresh entry, with zero
  cash, scaled units and carry and a stored ratio of 1:1. The coordinator's
  `_freeze` calls `sealUniverse`, which calls `sealForFork`. The latter
  checkpoints fees, reserves matured claims, and seals the resulting book.
  Take the source at this post-seal boundary. In a fixed-units trace,
  subsequent seals must leave all tracked live liabilities in the book.
  Collecting fees changes only fee escrow.
- **Child funding and inheritance.** The coordinator assigns a share of the
  sealed parent's cash and uses `requiredForkCash` to size the repair
  shortfall. `_initializeChildSettlement` passes the assigned cash and
  auction receipts to `createChildUniverse`, which pulls the auction
  collateral and passes their sum to `createChildBook`. The book requires a
  sealed source and caps funding by `requiredForkCash`. It writes the
  target into a fresh ID, copies scaled units and snapshot roots, and does
  not write the new ID's fee remainder. Child cash equals the supplied sum.
  Clock initialization and the optional zero-fee finality schedule leave
  the new child's tracked quantities unchanged. The source fee escrow and
  reserved claims stay with the source.
- **Reads and repair.** `requiredCash` rounds the scaled allocation up,
  includes carry, and rounds up again to raw cash. `isCashFunded` compares
  gross book cash against that read with `>=`. The book's `_quoteMint`
  rejects runoff, and `SecurityPoolServices.availableMintCapacity` returns zero capacity there.
  Fee mode is also gated by funding. `requiredForkCash` uses the child
  ratio and zero carry. Settlement's `_repair` reads the whole deficit,
  pulls that amount, and calls `topUp`. The direct book method adds the
  supplied cash and synchronizes fee mode without changing units, ratio or
  carry. The proof admits any direct addition up through the deficit.
- **Carry before the interval.** Write net scaled cash as gross cash times
  SCALE minus carry. A funded read is equivalent to having enough net
  scaled cash for the target ratio. A funded mint credits the ceiling of
  added units priced at the old net index, with the remaining deposit sent
  to `_carryDust`. Funded fee charging subtracts the floor of removed
  units at that index. A funded partial release subtracts either that
  floor via `_carryDust` or its further rounding down to raw cash.
  Splitting a carry into its quotient and remainder debits exactly that
  scaled amount. These mint and release bounds preserve the funded net
  index relative to the stored target. Removing all units via
  `_releaseUnits` clears the target and carry. Minting the first units of
  an empty book adds zero dust. Runoff releases skip dust carrying, while
  fee checkpointing is paused and the one-time resolution fee is
  conditional on funding. This covers the writers of the tracked fields:
  funded operations stay funded, and operations that can enter runoff
  introduce no carry. `reachable_valid` proves that fact on the
  projected transitions. Carry cannot simply be ignored for a fabricated
  source that is in runoff with nonzero carry, as the Lean regression shows.

## Theorem and assumptions

`Inv46.catalogue` starts with a reachable book with positive scaled units
in runoff. At every prefix of any finite successful fixed-liability trace,
the live units, `requiredCash` and `requiredForkCash` are unchanged. Cash
can be zero on a child, partial, one raw unit below target, or exactly the
target. The last two cases are runoff and funded, respectively. A fork from
a strictly underfunded book copies even the exact stored ratio.
At equality a subsequent fork can snapshot a different ratio with the same
raw threshold. `snapshot_start` also covers entering the interval from a
funded parent, including a parent with fractional carry and a non-unit ratio.

The proof models successful calls in natural-number arithmetic. Its
Solidity correspondence is a source audit checked against pinned sources
and independently rebuilt fixtures. The induction is over projected
operations, so the trusted correspondence includes EVM initialization,
checked arithmetic and rollback, `Math.mulDiv`'s full-precision rounding,
and the frame behavior of storage outside the four tracked quantities.
It assumes successful calls with representable on-chain operands and
intermediates, valid IDs and authorized custody. Separate safety properties
such as proving the uint256 domain for all reachable calls, ERC-20 custody,
auction clearing, and persistent-root correctness are outside this theorem.

The fixed-liability interval excludes live-unit changes from new fees,
mints, burns and finality reservations. It also caps funding at the current
threshold, as child creation and the production repair route do. The bare
authority-only `topUp` has no deficit cap, and a later fork of a live
overfunded book can snapshot the larger cash balance. The Lean precursor
model admits such donations when establishing the carry property.
