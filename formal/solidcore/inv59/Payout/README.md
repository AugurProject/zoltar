# INV-59 payout replay

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Run the payout projection with Python 3.10+, the checkout's Bun dependencies,
Solidity 0.8.35, and Lean 4.36.0.

```sh
python3 formal/solidcore/inv59/Payout/replay.py --solc /path/to/solc --lean /path/to/lean
```

The runner uses the parent INV-59 compiler-input and typed-AST checks at
source baseline `3cb143ecc5`. It checks `_capitalOwner` and `_settleOwner`,
resolves `commitmentIndex.claim(id)` to `SecurityPoolCommitmentIndex.claim`,
and checks that claim selects the leaf through `positions[id].node` after
`_touch(id)`, reads its ETH fees, and zeroes the same field. The runner
compiles only the Payout Lean modules in a temporary directory. The burn
address comes from the checked Solidity constant.

- `claim_after_materialization` connects the checked sum of stored owner fees
  and selected post-touch leaf fees to the payout. The continuation runs with
  the owner fee slot and selected leaf fee slot cleared. An owner with no
  position claims only the stored fee slot.
- `claim_failure_then_retry` covers both ledger-local funding and a Services
  pull. Funding acceptance is conditional on the pull, and the funding trace
  is empty when `pendingServiceCash` is zero. Refusal of the owner transfer
  restores the entire original projected state with an empty committed trace.
  Successful delivery on retry commits the conditional funding trace followed
  by the owner transfer, and clears both applicable fee slots.
- `service_burn_exact` and `local_burn_exact` invert successful nonempty
  flushes. Their trace equations give every ordered transfer as a sender,
  recipient, and amount. Settlement funding, when needed and nonzero, uses
  aggregate settlement fees. A ledger pull includes the assignment from
  Services to the ledger. The last transfer uses the selected burn queue
  amount and the fixed burn address.
- `Controls.lean` checks refusal and retry with and without a Services pull,
  invalid recipients, repeat claims, and incorrect, omitted, or reordered
  transfers. The fee-clearance negative control discards the leaf update
  during the first payout and demonstrates a second payout from the same
  leaf fees.

The projection takes the accounting checkpoint and successful `_touch` as
inputs. The leaf fee map represents post-touch amounts, with the checkpoint,
vesting, and index arithmetic abstracted. The owner key comes from the
checked `_capitalOwner` selection, and position routing is held at the selected
checkpoint. Initialization, reentry eligibility, the repair-cohort exclusion,
and successful non-fee portions of claim and settlement are premises of the
owner case. The retry uses the same accounting snapshot and recipient.
Delivery results abstract the checked external calls. EVM rollback is a
semantic premise of `committed`.
