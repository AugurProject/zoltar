# INV-59 canonical WETH delivery

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

> Deferred service cash has an owner or a fixed burn destination. Claiming a capital ledger’s assigned cash cannot consume its neighbor’s allocation. Flushing a pending burn pays only the burn address. If delivery reverts, the pending amount remains claimable and can be flushed after delivery resumes.

Baseline `fd1498b84e2527472e6cb584dc394ad9b9ae2683`. This extends
[ServiceWrites](../ServiceWrites/README.md) at the same eligible accounting
snapshot and reuses the ordinary WETH transfer projection from
[INV-58 CanonicalWithdrawal](../../inv58/CanonicalWithdrawal/README.md).

## Installed collateral and caller identities

The pool constructor takes `origin.collateralToken` and stores it as an
immutable. It passes the pool address to the Services deployer and to the
Settlement deployer during staged setup. The Settlement deployer reads the
pool's collateral and passes it into the Settlement constructor. Settlement
stores that token and its initialization binds the pool's Services as the
only caller of `withdrawServiceFees()`. Services looks up the token from
its bound pool. The capital clone uses its implementation's immutable pool
address, and the pool registers the clone in `capitalLedger[universeId]`
and initializes it with the same Services. The lifecycle delegate executes
in the clone's context. Consequently Settlement, Services, and the ledger
are the WETH senders on their respective legs, even when a user or another
module initiates the outer call.

Applying the proof to an installation requires evidence for these instance
bindings and runtime implementations, including that the *pool's configured
token* runs the pinned WETH9 implementation. The deterministic WETH step in
`tooling/contracts/uniswap-deployment.mts` takes its init code from the
repository WETH9 artifact, checks the CREATE2 address and associates the
expected runtime hash. These are provenance inputs for that deployment
path. Published WETH entries use separate deployment evidence. The replay
performs no RPC lookup or runtime attestation. A WETH symbol, a published
address, a network default, or pool admission alone cannot establish that
this source projection applies.

## Theorems and limits

- `transfer_eq` gives the debit and subsequent checked credit, including
  the live destination read when the keys alias. `transfer_frame` derives
  the frame for every other account directly from those two mapping writes.
  The checked WETH body returns ABI true on success and makes no external
  call. Read-only `balanceOf(address)` returns the uint256 in that same
  mapping.
- `send_eq_write` connects the complete WETH balance map after both delta
  checks to ServiceWrites. `accepted_reads` connects those actual reads
  and the successful WETH return value to the base SafeERC20 acceptance
  predicate for distinct endpoints. A funded positive self-transfer can
  succeed in WETH and still fail the caller's delta checks.
- `route_correspondence` composes over each ordered positive trace.
  `canonical_payout` gives endpoint deltas relative to the post-funding
  snapshot. Its audited plan roots give the assignment and its neighbor
  frame, the selected owner recipient, both fixed burn destinations, and
  the empty Services burn case. A positive Services burn still needs a
  hypothetical seeded entry, as the existing reachability theorem shows.
- `canonical_failure_after_funding` proves that a refused final send after
  successful tentative funding aborts the whole operation. `rollback_retry` restores the modeled queues, balances and empty
  committed transfer trace and commits a successful retry from the same
  queues. Its balance equation starts at the retry's opening WETH balances.
  With identical inputs and enough gas for the modeled path, a failed WETH
  delivery deterministically fails again. The replay covers a final burn
  that is short after tentative custody funding, its rollback, and a
  successful retry after a separate WETH transfer funds the restored ledger.

The source-to-Lean translation is handwritten. It takes ordinary EVM call
context, ABI decoding, uint256 words and atomic rollback as semantics. It
assumes enough gas, coherent deployed state, and the eligible ServiceWrites
snapshot, including its scope for checkpointing and owner settlement.
Events and state outside the projection are omitted. The argument gives
neither solvency nor eventual success. For other collateral, a separate
implementation correspondence must justify truthful before and after
reads, SafeERC20 return handling, exact transfer effects and the frame for
all unrelated balances and accounting state, including any callbacks.
Endpoint delta checks alone leave that frame open.

## Focused replay

Run with installed checkout dependencies, Python 3.10+, Lean 4.36.0 and
solc 0.8.35. Tool locations can be supplied explicitly.

```sh
python3 formal/solidcore/inv59/CanonicalDelivery/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The runner checks the literal catalogue text, pinned imported proofs,
INV-59 typed bodies, installation source edges and writer census, and the
INV-58 compiler checks for
the WETH getter layout and transfer dispatch. It compiles the focused
dependency closure in a temporary directory, with warnings treated as
errors, and audits each local theorem plus the imported roots used by
the route and accounting arguments.
