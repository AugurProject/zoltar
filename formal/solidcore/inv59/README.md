# INV-59 — Deferred service cash

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Use the [current payment replay](Current/README.md) at its compiler baseline
`6d939ad55a`. The Services change entered at `a6fa932901`. The source and replay description below refer to the
historical baseline.

Baseline `3cb143ecc5d02b4683f8d2639c0fa1993a699673`, entry `inv-59` in
[`docs/reference/invariants.html`](../../../docs/reference/invariants.html).
The replay uses the repository's main Solidity compiler inputs and checks the
typed AST before materializing the Lean projection. It prints the writer
census, compiler-derived selectors and theorem axiom dependencies.

```sh
python3 formal/solidcore/inv59/replay.py --solc /path/to/solc-0.8.35 --lean /path/to/lean
```

Two additional replays check how cash reaches its destination. Run all three for the complete package.

- [Collection](Collection/README.md) follows all eight direct callers of `_collectFees` and checks the timed and resolution credits against the amount collected.
- [Payout](Payout/README.md) follows the owner's stored and accrued fees through a failed delivery and an eligible retry at the same accounting snapshot. It also derives the sender, recipient and amount of every transfer in a successful nonempty burn flush.

Requires Python 3.10+, Bun with the checkout's dependencies, solc
`0.8.35+commit.47b9dedd` and Lean 4.36.0. The replay builds three new Lean
modules in a temporary directory. It does not invoke the shared SolidCore
replay or the existing collateral tests.

## Catalogue clauses

| Clause | Production source and proof |
| --- | --- |
| Deferred service cash has an owner or a fixed burn destination | Services credits the resolution fee in `onQuestionFinalityChanged` and timed fees in `_creditTimedFees`. Both key the credit by the address returned by the pool's canonical `capitalLedger(universeId)` mapping. The lookup for timed fees is in `_creditUniverse`, including calls through `_creditSnapshot`. `credit_owned` proves checked addition at the assigned address and the frame for every other address. The distinct capital-ledger scalar `pendingBurnCash` holds the unassigned portion returned by the commitment index. `local_burn_credit_owned` places it in the ledger instance that earned it. Both burn selectors use the same fixed address. |
| Claiming assigned capital cash cannot consume a neighbor's allocation | Services `withdrawCapitalCash()` (`0xf933301f`) reads and clears only `pendingCapitalCash[msg.sender]`, then sends that exact amount to `msg.sender`. `withdrawal_neighbor` gives the storage frame on success and `withdrawal_success` gives the transfer trace. `claimEarnings(address)` (`0x9ab891ba`) checkpoints and delegatecalls the lifecycle implementation, preserving the ledger address for its external Services call. Its owner-selected recipient can receive the owner payout. The intermediate assignment from Services still goes to the ledger. `claim_neighbor` gives the frame over this composed payout. |
| Flushing a pending burn pays only the burn address | Services `flushBurn(uint248)` (`0x8ad1ff6e`) selects the caller-supplied universe key and has no recipient argument. Capital `flushBurn()` (`0x8d949f20`) selects only that ledger's scalar. `service_burn_success` and `local_burn_success` give the transfer traces. The final outgoing burn in either case targets `Constants.BURN_ADDRESS` (`0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF`). A nonempty flush may first fund Services from settlement and, for the ledger burn, fund the ledger from Services. These custody movements are included in the traces. Empty flushes initiate no transfers. |
| If delivery reverts, the pending amount remains claimable and can be flushed after delivery resumes | The queues are cleared before external delivery and the checked calls propagate failure, including a failed final owner or burn send after earlier funding succeeded. `withdrawal_abort`, `service_burn_abort`, `local_burn_abort` and `claim_abort` bind those paths to frame rollback. `failure_then_retry` composes any such failure with the later success equations, using the restored pre-attempt state. `retry_local_burn` connects refusal and later acceptance by the token directly to restoration, burn delivery, and queue clearance. A completed withdrawal clears its slot. A completed burn flush clears its selected queue, so repeating it without a new credit takes the corresponding zero path. |

`withdrawServiceFees()` (`0xd72e481d`) is an intermediate custody movement.
It clears the **aggregate** settlement queue and pays Services. Individual
capital allocations and burn amounts remain distinguished by the Services
queues and ledger storage. The proof makes no claim that the settlement
movement is limited to the caller's allocated amount.

## Writer census and reachability

- Services `pendingCapitalCash` has two checked increments and one
  caller-keyed clear. The matching ledger-side `pendingServiceCash` mirror
  has two credits and one clear in `_sendCollateral`.
- Services `pendingBurnCash` has one checked increment in the private
  `_burn` and one universe-keyed clear in `flushBurn(uint248)`.
  The compiled source has no resolved reference to that private function.
  The mapping starts at zero and the reachable flush only writes zero
  (`service_burn_stays_empty`). Its positive-amount theorem describes
  that selector's behavior on a hypothetical nonzero entry.
- Capital ledger `pendingBurnCash` has one checked increment in
  `_creditEarnings` and one clear in `flushBurn()`. The existing
  `securityPoolCollateral.test.ts` exercises this queue. The census
  distinguishes its declaration in `SecurityPoolCapitalState` from the
  same-named mapping in Services.
- Settlement `pendingServiceFees` has one increment in `_collectFees`
  and one clear in `withdrawServiceFees`. The latter requires Services as
  caller. All three payout entry families have their source reentry guards
  checked. They reject nested entry while the relevant guard is held.

## Proof boundary

The Lean projection is a source-level model gated by exact typed-AST
statement and modifier checks and a declaration-resolved writer census.
The translation from the checked statements to Lean is handwritten. The
model takes SLOAD/SSTORE key separation, Solidity checked arithmetic,
ordinary CALL and DELEGATECALL contexts, and EVM frame rollback as semantic
premises. Production deployment wiring and canonical lookup identify the
participants. The model abstracts checkpoint and index vesting arithmetic,
owner authorization before the payout, gas, and independent callbacks. The
neighbor statement concerns debits from this withdrawal. A callback that can
legitimately reach an accounting credit may grow an allocation independently.
The pure projected frame equations exclude interleaved credits.

For nonzero amounts, Services `_send` resolves the configured collateral
and calls `Collateral.send`. That function observes balances, invokes
`SafeERC20Ops.safeTransfer` with `transfer(address,uint256)`
(`0xa9059cbb`), and checks exact recipient and sender deltas using
checked addition. The transfer needs code at the token address and an EVM
success flag, with empty returndata or a nonempty payload that decodes to
true. `positive_token_delivery` proves this acceptance condition for
available balance observations. A failed balance read, a token revert,
false or invalid return data, a bad delta or arithmetic overflow can stop
delivery. The proof depends on truthful balance observations for any
economic interpretation and does not establish token internals, solvency,
irrecoverability of the burn address, or eventual success.

A retry theorem is conditional on another eligible invocation with the
relevant restore state and every required funding and payout leg completing
successfully. A paused or blocked token can keep reverting indefinitely.
