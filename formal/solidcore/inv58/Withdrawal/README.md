# INV-58 withdrawal accounting

This slice strengthens the [published INV-58 proof](../README.md) at baseline
`df6eec285c595010382aa7bed1ec0fae2342bc06`. It reuses `released`,
`maxWord`, `updateSlot`, `authorized`, and the sentinel arithmetic from
`max_withdrawal`.

```sh
python3 formal/solidcore/inv58/Withdrawal/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35
```

Replay compares the exact catalogue heading and property, the original Lean
module, and the scoped Solidity import closure with the named Git baseline.
It normalizes the pinned OpenOracle 0.8.28 pragmas in memory for solc 0.8.35,
then checks the source statements, compiler declaration references and mapping
types. Lean runs with warnings treated as errors and exact axiom sets checked
for the seven exported guarantees. The runner needs Python, Git with the
baseline object, solc and Lean.

## Source correspondence

- The single and batch selectors call the same helper. The single selector
  checks the caller, recipient and configured token. The batch passes
  collateral then REP, both to the sponsor.
- The escrow calls `withdrawTo` with the selected token, maximum uint256 and
  the chosen recipient. OpenOracle reads and writes the same
  `tokenHolder[msg.sender][tokenToGet]` location. At that call site,
  `msg.sender` is the escrow. In Lean this is `holder escrow token`, which
  is separate from the external token balances.
- The oracle adapter sends from the oracle to the chosen recipient. The escrow
  reads its own balance on the same token after the oracle call and its adapter
  forwards that amount to the same recipient. `balances token account` selects
  an instance's balance map before reading or writing an account key. Each
  modeled transfer debits the sender and credits the live recipient entry in
  that map. The compiler checks resolve REP's inherited getter and transfer
  chain to the same `_balances` declaration. Configured collateral uses the
  exact-transfer interface premise below.

## Guarantees

`single_accounting` proves that success leaves the selected oracle slot at its
sentinel, clears the escrow's selected external balance, and credits the
chosen recipient by the released amount plus the escrow residual. If the
recipient is the oracle, its self-transfer contributes zero net credit.
Other oracle entries, other token maps and unrelated selected-token account
entries stay unchanged. Redirecting success implies a sponsor caller.
`both_accounting` gives the same selected-slot, escrow and sponsor results for
both distinct tokens relative to the original input.

`rejected_oracle` captures the failure after an oracle-slot debit.
`rejected_residual` captures failure after the oracle send succeeded.
`single_rollback` and `batch_rollback` restore the entire input state, including
a successful first leg when the second fails.
`sponsor_delivery_after_failed_batch` shows that any caller can subsequently
deliver a supported ready leg to the sponsor while preserving the other token.
Examples check redirected and batch delivery, rejected redirection, both
transfer failure points, and independent delivery after rollback.

## Model boundary

The Lean program is a hand-translated projection of compiler-checked source
edges. It uses standard EVM atomic rollback as the semantics of the outer
withdrawal frame. The pending state on failure records prior completed writes
within that frame. Token subcall internals, including transient writes within a
rejected transfer, are abstracted by the response.

The model assumes an already configured and funded escrow with distinct
nonzero ERC20 token addresses, bounded uint256 state, truthful balance reads,
exact transfers, and no interleaved effects on the modeled maps. Send success
requires sufficient balance and room in the destination word. The proof covers
the current oracle credit and external token balances, regardless of how the
escrow obtained them. The scoped replay checks compiler AST and storage layout
and uses the published arithmetic directly in Lean.

### Applying the frame to a configured pool

The oracle address supplied to SecurityPoolFactory must run the reviewed
OpenOracle implementation. The factory passes that address to the feed
deployer, and the feed passes its immutable oracle to each report escrow.
The escrow uses that address for withdrawal.
[Factory feed deployment](../../../../solidity/contracts/statoblast/factories/SecurityPoolFactory.sol#L286)
· [Escrow creation](../../../../solidity/contracts/statoblast/SharedPoolPriceFeed.sol#L305)

OpenOracle credits both reporter slots before it calls the settlement callback.
For a later withdrawal, take the opening balances at withdrawal entry, after
settlement and any intervening callbacks have committed. For a withdrawal
made during a callback, take the balances at that nested entry. Its effects
persist only if the enclosing frames commit. The withdrawal frame ends when
the escrow returns after both the oracle transfer and any residual transfer,
including calls made by the tokens. A failed batch restores its own entry
state. Independent delivery after rollback requires the chosen leg to succeed
from that restored state, as expressed by the theorem's `ready` premise.
[Settlement and oracle withdrawal](../../../../solidity/contracts/statoblast/openOracle/OpenOracle.sol#L527)
· [Escrow withdrawals](../../../../solidity/contracts/statoblast/SharedPoolReportEscrow.sol#L73)

For REP deployed with this repository's ReputationToken code, the inherited
ERC20 balance getter reads the balance mapping. A successful ordinary transfer
debits and credits the specified accounts by the transfer amount and emits an
event without calling the recipient. The repository's WETH9 implements the
same properties on its ERC20 transfer path. For those implementations the
transfer bodies supply the exact-balance and callback-frame premises.
[REP](../../../../solidity/contracts/ReputationToken.sol)
· [ERC20 balance and transfer](../../../../solidity/contracts/ERC20.sol#L89)
· [WETH9 transfer](../../../../solidity/contracts/statoblast/WETH9.sol#L41)

The pool constructor checks that collateral has code and excludes canonical
REP. For any other configured implementation, applying the accounting theorem
requires evidence that its balance reads are truthful, successful transfers
have the modeled effects, and nested calls cause no additional writes to any modeled oracle slot
or token balance throughout the withdrawal frame. This includes the selected
oracle slot and the oracle, escrow, and recipient balances for the token
being paid. For example, an oracle deposit credits a beneficiary's token
slot through `_credit`; the frame requires that slot to follow exactly the
writes in `runLeg` and `move`. Pool admission alone leaves these conditions
open. The same implementation check applies to
an externally supplied genesis REP address.
[Collateral admission](../../../../solidity/contracts/statoblast/SecurityPool.sol#L165)

## Lean 4.36 axiom delta

Under Lean 4.36 one report gains `Quot.sound`; `replay.py` pins exactly this delta for that theorem.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv58.Withdrawal.rejected_residual` | `propext` | `propext, Quot.sound` |

The axiom enters through Lean core: `rejected_residual` → `Lean.Grind.instIsPreorderNat`
(`Init.GrindInstances.Ring.Nat`) → its auxiliary proof → `Lean.Omega.combo_sat'` (`Init.Omega.Constraint`). The migration's tactic edits are axiom-free (`if_pos`/`if_neg`/`if_true`/`if_false` and their `ite_*` replacements depend on no axioms); definitions and statements are unchanged. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value to the axiom.
