# INV-59 canonical WETH delivery

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

> Deferred service cash has an owner or a fixed burn destination. Claiming a capital ledger’s assigned cash cannot consume its neighbor’s allocation. Flushing a pending burn pays only the burn address. If delivery reverts, the pending amount remains claimable and can be flushed after delivery resumes.


Baseline `50b17d0297bc31ab6170ce60165718e190effe16`.

## Read boundary

`EntryReads.lean` evaluates the payout suffix from decoded storage fields
represented by bounded words. `Slot` names logical Solidity locations
after mapping addressing and field extraction. Addresses, universe IDs,
position IDs and the index's leaf fee field have the widths of their
Solidity declarations. The Lean adapter assumes valid decoded values
for these narrower fields and coherent mapping and instance bindings.

- Services reads the assignment at the effective caller, rejects zero,
  clears that key, and calls Settlement. Settlement reads and clears its
  single fee queue and sends the saved amount to Services if positive.
  Services then pays the caller the saved assignment. An assignment read
  from the ledger's nested call uses the ledger's address.
- Lifecycle claim uses the ledger execution context of the delegatecall
  and preserves the external caller. The `reportOwner` override is
  selected only under the source self-caller and nonzero guard.
  `executeClaim` reads this override and the queues from one snapshot.
  `claim_execution` and `claim_retry` use that same owner selection.
  The chosen owner's stored fee word is read after optional position
  settlement. With a position, the index reads its selected leaf fee
  after touching the tree, clears that leaf fee, and the ledger adds
  the returned fee using checked uint256 addition. The saved total is
  used after clearing the chosen owner's fee word.
- The ledger and Services each read and clear their own burn queue at
  the selected ledger or universe. Both select the pinned burn address.
  At zero they commit an empty transfer trace. A positive ledger payout
  reads the ledger's service marker, clears it if nonzero, and invokes
  the assignment withdrawal before its terminal send. The marker is a
  branch condition and the Services word supplies the assignment amount.
  The empty Services branch is the reachable branch in the audited
  production source, which initializes the queue to zero and has no
  caller of its sole credit function. The seeded positive fixture checks
  the conditional body semantics.
- The model returns the nominal amount and selected recipient as
  accounting observations. The Solidity entry points have void ABI
  returns. Those observations commit only when the entry succeeds.

`plan_from_reads` derives the ServiceWrites plan from the read result.
The exact route equations give the ordered funding and terminal payments
and the selected queue updates. `payout_from_reads` supplies the resulting
plan to `canonical_payout`, which derives the endpoint deltas from a
successful canonical delivery. Queue frames follow from the keyed clears
in the route equations and the funding, entitlement and burn frame
lemmas. `balance_neighbor` gives the frame for every WETH balance outside
the trace endpoints. `retry_from_reads` restores the projected queues and
balances and discards the tentative trace after a failed delivery. Its
retry is conditional on successful sends from the restored queues with
the retry's opening balances.

The lifecycle input uses the post-checkpoint ledger snapshot and the
post-touch fee word of the selected index leaf. This suffix correspondence
assumes the checkpoint, guards and out-of-projection materialization
succeed. Checkpointing, lazy tree propagation, retirement REP accounting,
position resets, gas, event logs and storage other than the stated
projection are outside the executable model. Neighbor frames for the
claim apply to this snapshot after checkpoint and touch. Rollback of the
outer EVM transaction, including any work before the modeled suffix, uses
ordinary EVM call and delegatecall atomicity.

## Deployment and token domain

Use the pool's initialized Settlement and Services instances, the pool's
registered and initialized capital ledger clone, its own commitment
index, and the lifecycle implementation bound to its capital
implementation. The pool binds Services, Settlement authorizes that
Services instance, and the ledger stores the same Services and an index
whose capital authority is the ledger. The respective execution addresses
are the WETH senders on the Settlement, Services, and ledger legs.

The configured collateral must be the same installed WETH9 instance on
all three legs, with the pinned repository implementation of
`balanceOf` and `transfer`. Balances are its uint256 mapping values, and
each positive send uses the pinned SafeERC20 and Collateral delta checks.
The [CanonicalDelivery provenance boundary](../CanonicalDelivery/README.md)
describes the repository CREATE2 deployment path and the separate
provenance needed for published WETH entries. This replay checks source
and compiler evidence. Applying it to a deployed pool requires independent
instance and runtime evidence.

## Focused replay

```sh
python3 formal/solidcore/inv59/EntryReads/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

Native solc 0.8.35 checks the typed source boundary, entry ABI, storage field
types, owner and position reads, installation edges, queue writer census
and WETH semantics used by the pinned interpreter. Lean 4.36.0 evaluates
concrete decoded queue, owner, leaf and WETH words through the entry and
token models. The examples assert both funding legs where applicable,
nominal outputs, keyed frames, the empty burn paths, and conditional
retry after a separate WETH top-up. The runner compiles the focused
dependency closure, checks one axiom report per local theorem and checks
the imported reports against the standard Lean axiom allowlist.
