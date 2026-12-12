# INV-59 service writes

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

> Deferred service cash has an owner or a fixed burn destination. Claiming a capital ledger’s assigned cash cannot consume its neighbor’s allocation. Flushing a pending burn pays only the burn address. If delivery reverts, the pending amount remains claimable and can be flushed after delivery resumes.

Baseline `45b5bbdd598a3b718a3a98978bb347123f5efb71`. The replay compares
the quotation with the catalogue and uses the existing INV-59 compiler-input
pin, typed statement checks, writer census, and owner-claim bindings. It imports
the base credit and reachability proofs and the Payout projection.

| Entry | Ordered delivery on the positive path |
| --- | --- |
| Services `withdrawCapitalCash()` | Optional aggregate Settlement → Services funding, followed by the selected assignment from Services to its caller, the capital ledger. |
| Ledger `claimEarnings(recipient)` | Optional Settlement → Services → ledger funding when the ledger mirror is nonzero, followed by ledger → selected recipient for the checked sum of stored and materialized owner fees. |
| Ledger `flushBurn()` | The same conditional ledger funding, followed by ledger → the Solidity burn constant for the selected ledger's pending burn amount. |
| Services `flushBurn(universeId)` | Optional aggregate Settlement → Services funding, followed by Services → the same burn constant for the selected universe entry. The existing reachability proof gives the empty mapping case. The positive branch is conditional on a seeded entry. |

The plan theorems produce the ordered sends and the queue updates from the
existing Payout definitions. The assignment clears only the caller's slot.
The ledger funding frame preserves each distinct capital allocation. The base
credit theorems cover credits keyed by the canonical ledger and unassigned
fees entering its local burn scalar.

`write_matches_token` connects each positive leg to the existing INV-59
token acceptance predicate. The write takes the checked endpoint observations
and frames every other address. `final_delivery` proves that the endpoint
receives exactly the selected pending amount above its post-funding balance.
`writes_balance` gives the equation for every address across the whole trace

```text
after(address) + outgoing(address) = before(address) + incoming(address)
```

This includes custody funding and applies when the eventual owner recipient
also participates in an earlier leg. `failure_after_funding` covers refusal
of the final send after completed tentative funding. `delivery_reverts`
restores the queues and balances and leaves an empty committed trace.
`delivery_retry` starts with those restored queues and balances and commits
the same planned sends once delivery succeeds. The cleared assignment and
burn cases cannot deliver the spent amount again without a new credit.

## Source assumptions

- The model uses the installed canonical caller and collateral wiring, a
  single collateral token for the modeled participants, and ordinary CALL
  and DELEGATECALL contexts. It starts at the eligible accounting snapshot
  used by the existing Payout proof. Reentry, checkpoint and owner selection,
  non-fee owner settlement, and successful fee materialization are scoped as
  in that proof. A ledger pull needs a positive Services assignment.
- Addresses and initial balances are valid EVM words of their respective
  types. A positive payment needs distinct endpoints. With truthful reads,
  the two checked positive deltas for a self-transfer cannot both hold.
  Addresses may occur in multiple legs with different roles.
- The observer uses the actual pre-leg balances for the two before reads.
  A completed observation supplies truthful post-call endpoint balances
  after the checked SafeERC20 call and available balance reads. Missing or
  refused observations fail the write. A completed transfer changes balances
  only at those endpoints. That frame is a scoped token assumption because
  the Solidity helper checks only the two endpoints.
- The model takes transaction-frame rollback as an EVM premise. No independent
  callback or intervening transaction changes the modeled queues, wiring, or
  balances across the attempt and retry. Retry requires a fresh eligible call
  and successful observations and checks at each required leg. Delivery can
  keep failing. The fixed burn destination is an address-level result.

## Focused replay

Run from the checkout with installed Bun dependencies, Solidity 0.8.35, and
Lean 4.36.0.

```sh
python3 formal/solidcore/inv59/ServiceWrites/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35
```

The runner stages only the imported INV-59 modules and this extension in a
temporary directory. It requires a matching axiom report for every local
theorem and rejects warnings and axioms outside the standard Lean allowlist.
The examples cover assignment, owner payout with an overlapping custody
address, a failed burn after funding and its successful retry, an empty repeat
flush, and the scoped positive Services burn.
