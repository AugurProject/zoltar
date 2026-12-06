# INV-20 controller close reads

Reviewed baseline `e5062a58ccb8998d876ea3bea7210f2977846abb`.
The earlier commit `2d7e4fe31a` is the input provenance recorded by the
published INV-20 source binder. The manifest pins the inputs as they appear
at the reviewed baseline. This proof covers the first authorized finalization
of a successfully opened repair auction for a prepared, non-genesis native
child. The comparison uses the same auction at its fixed close and at a
later first finalization, before child activation.

- `canonical_step` projects the INV-28 canonical write into the INV-20 quote
  read: observation time, raw price, both funded limits and ordinary expiry.
  A newer accepted report supplies the whole tuple. An equal-time attempt
  keeps the first tuple, and an older or rejected attempt leaves it in place.
  `canonical_replay` lifts this to the committed completion sequence.
  `selected_at_close` derives a strictly pre-close selected timestamp from
  zero initialization, the authenticated settlement timing and the
  controller's reporting cutoff. `quote_after_close` freezes all five
  projected values through the later first read.
- `capital_reads` derives equality of the controller's chosen commitment
  and the child's indexed commitment, and derives zero demand. The same
  exported position supplies the controller addition and the index import.
  `capital_after_choices` derives equality of the close and finalization
  capital reads from the time guard. The exposure checked by the adapter is
  therefore the chosen commitment plus target lots times lot size. Its
  REP funding threshold is the adapter inventory.
- `native_after_close` derives the fork disjunct from the actual native
  timestamp write and the same parent's schedule. `close_operands` invokes
  the published delayed-close result and derives equality of both actual
  engine arguments, the cap and the grid-rounded floor. `live_eligibility`
  states the exact funded final-day condition for that read, including
  equality at both funding bounds and at the start of the final day.
  The expiry getter does not enter the predicate. `example_constructor_bounds`
  checks a 480-second challenge, a 30-second dispute delay, a 140% dispute
  multiplier, and total fees of 200 below the uncertainty of 100,000 on the
  oracle's 10,000,000 scale. It also checks the priority fee ceiling, minimum
  report collateral, minimum commitment, security multiplier, and REP grid
  bounds. `example_opening` selects the canonical report immediately before
  opening at the last permitted instant. The quote is fresh, covers both
  exposures, and backs a floor of 63 raw REP units for the single lot.
  `expired_edge_example` checks both funded limits at equality, the final-day
  and native cooldown boundaries, and the engine's cap and floor of one lot
  and 63 raw REP units at both reads.

## Source correspondence and scope

The adapter created by the coordinator captures the pool, child and native
parent recapitalization deadline. The pool's feed lookup addresses the
factory's get-or-create entry for that pool and child. The native fork read
uses the same child in Zoltar. The adapter passes its fixed deadline to
`_fundedQuote`. The time guard makes its subtraction exact on the branch that
reaches it. The eligibility branch passes the target and a rounded floor
using the canonical raw price, immutable uncertainty, opened lot size,
multiplier and grid. The other branch passes two zeros. The child remains
started and unready at those reads. The coordinator installs any auction
cohort and finishes imports only after the adapter returns.

The feed starts with default-zero storage. Before start the reporting gate
is closed. The post-start history accounts for authenticated escrow callbacks
and recovery from a stored settlement through their shared completion. The
feed requests seconds mode and full storage. In a successful oracle
settlement, the final report timestamp plus challenge is at most the block
timestamp stored as settlement time. A callback runs at settlement or
recovery reads that settlement later. This supplies `Attempt.authentic`.
The completion gate uses the actual child fork slot, branch status and
native deadline. Remaining validation, the base-fee guard, callback/recovery
authenticity and successful commitment of the tail supply the attempt inputs.
An older timestamp may be abstracted as passing the other checks since the
strict comparison still prevents a canonical write. No operation-dispatch
behavior is asserted by that abstraction.

The capital projection begins at fresh child ledger and index creation.
During import the approved index insertion creates a leaf with the exported
commitment. Tree repair and rotation preserve the leaf sum by refreshing
parents from their children. The three cohort roots supply the commitment
returned by `totals`, regardless of the separate healthy-commitment return.
Ordinary index mutations require sealed imports. Demand increases through
`setDemand` and settlement repair require active capital. Synchronization
can only reduce demand, which starts at zero. Successful writes outside
choice and before the first adapter read therefore frame the three projected
capital fields. The post-close trace treats that frame as a transition, and
its lower timestamp bound contradicts any further choice. Lot size and
target are fixed after successful open, which itself must precede close.

Solidity execution is a correspondence premise. This includes canonical
contract identities and delegate storage, distinct parent and child with
matching native and controller parent records, no reverted writes in the
trace, monotone block time, successful ABI and static reads, and representable
arithmetic. The proof uses the source-audited leaf-sum and mutation frame
described above. It does not interpret the AVL tree or EVM bytecode.
The fork comparison uses a fork already recorded by the time of the
delayed read. The floor projection assumes the successful arithmetic branch
with positive divisors and the configured uncertainty in range. The example
uses a branch started at choice expiry with nonzero parent fork units, no
chosen capital, a shortfall of 100 raw collateral units and an inventory of
100 raw REP units. The auction opens once, after the accepted settlement in
the same timestamp. Canonical dependencies, custody, the report completion
tail and the successful native fork write remain correspondence premises.
Equality of the engine operands rules out cancellation **by the native fork
gate**. It does not guarantee positive fill, prove the bid book or refund
history, or guarantee external token transfers and successful finalization.
Unopened, activated, and already-finalized paths are outside the domain.

## Focused replay

Use Python 3.9 or later, Lean 4.36.0 and native solc 0.8.35.

```sh
python3 -IB formal/solidcore/inv20/ClosingRead/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The replay checks the reviewed-baseline Solidity, published proof and
catalogue input hashes and the literal INV-20 catalogue text. It uses solc's
typed AST ranges to check the published INV-20 anchors and the additional
constructor, opening, close, capital and floor anchors.
The oracle's exact pragma is normalized in memory for this invocation.
The Lean modules are source-level projections with generated numeric
constants. Replay compiles the published INV-28 and INV-20 dependencies and
the close proofs in temporary storage, with warnings as errors and exact
axiom-report coverage. It uses neither Git objects, a SolidCore checkout,
network access, package dependencies nor historical suites.
