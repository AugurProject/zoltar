# INV-58 — Escrow delivery rights

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`. On main the escrow, OpenOracle and the
two SafeERC20 adapters differ from the previous baseline `7b21d74f8c` only in pragmas;
the feed reaches `_createReportEscrow` through the private `_requestPrice`.
The [catalogue entry](../../../docs/reference/invariants.html#inv-58) states:

> Anyone may deliver a released report token to its sponsor. Only the sponsor may redirect the delivery. When one report token cannot be delivered, independently withdrawing the other preserves both its recipient restriction and the unwithdrawn claim.

Run the new proof with Python 3 and Lean 4.36.0.

```sh
python3 formal/solidcore/inv58/replay.py --lean /path/to/lean
```

The runner verifies the SHA-256 digests of the catalogue and reviewed production
files against the baseline before checking the Lean module. It treats Lean
warnings as errors and checks the printed axiom dependencies. It uses no
generated Solidity artifacts or historical proof modules.

## Source correspondence

- Both public funding requests use private `_requestPrice`, which passes
  `msg.sender` into `_createReportEscrow`. That function creates a fresh
  escrow with the caller as sponsor, sets the initial reporter to the escrow
  address, and sets token1 and token2 to collateral and REP. The escrow
  constructor stores the participants as immutables. Only the feed can
  call `start`, which funds the report through OpenOracle with both internal
  balance flags disabled.
  [SharedPoolPriceFeed.sol](../../../solidity/contracts/statoblast/SharedPoolPriceFeed.sol#L256),
  [SharedPoolReportEscrow.sol](../../../solidity/contracts/statoblast/SharedPoolReportEscrow.sol#L19)
- OpenOracle rejects identical token addresses when creating a report and
  initializes the reporter's sentinel slots. When a dispute replaces the
  reporter, it can credit the previous reporter for one asset. Settlement
  credits the current reporter in both assets. Accordingly, a released report
  claim means a withdrawable amount in the escrow's oracle slot, irrespective
  of the feed's acceptance outcome. It need not wait for final settlement.
  [OpenOracle.sol](../../../solidity/contracts/statoblast/openOracle/OpenOracle.sol#L143)
  (`report`, `dispute`, `settle`, `_getDustAmounts`)
- The batch selector invokes the helper for collateral then REP, both to the
  sponsor. The single selector requires either a sponsor caller or a sponsor
  recipient, rejects the escrow recipient, and accepts only the configured
  pair. Both enter the same helper. The helper calls `withdrawTo` at the
  maximum uint256 amount. Because the external oracle call comes from the
  escrow, the slot is `tokenHolder[escrow][token]`, regardless of the external
  caller or recipient. Calling the oracle's withdraw selectors directly uses
  the direct caller's own slot. The escrow's startup ERC20 approvals are
  distinct from OpenOracle internal allowances, and the escrow exposes no
  path to grant the latter.
  [SharedPoolReportEscrow.sol](../../../solidity/contracts/statoblast/SharedPoolReportEscrow.sol#L70),
  [OpenOracle.sol](../../../solidity/contracts/statoblast/openOracle/OpenOracle.sol#L553)
  (`withdraw`, `withdrawTo`, `_withdraw`, `internalTransferFrom`, `approveInternal`)
- `_withdraw` rejects a zero destination even when the credit is empty. It
  skips a slot of 0 or 1. Otherwise it debits the withdrawable amount before
  calling `_transferTokens` with the oracle as sender and the chosen recipient
  as destination. The escrow then observes its own balance of the same token
  and forwards any nonzero amount to the same destination. The two safe
  transfer adapters propagate failed calls and enforce their respective
  return-data checks. The escrow's typed `balanceOf` call can also fail.
  [OpenOracle.sol](../../../solidity/contracts/statoblast/openOracle/OpenOracle.sol#L568),
  [Oracle SafeERC20.sol](../../../solidity/contracts/statoblast/openOracle/openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol#L171),
  [SafeERC20Ops.sol](../../../solidity/contracts/SafeERC20Ops.sol#L12),
  [SharedPoolReportEscrow.sol](../../../solidity/contracts/statoblast/SharedPoolReportEscrow.sol#L85)

## Checked guarantees

| Catalogue clause | Lean result |
| --- | --- |
| Anyone can deliver to the sponsor | `anyone_delivers_to_sponsor` reduces a supported single-token sponsor delivery to the same leg for every caller. `both` has no caller input. `both_transfer` checks the recipient and token of every outgoing transfer in a successful batch. |
| Only the sponsor can redirect | `unauthorized_redirect` rejects a non-sponsor caller naming a non-sponsor recipient before delivery. `single_success` recovers the full authorization, token and recipient guards from success. `single_transfer` checks the destination for each outgoing oracle or escrow transfer and ties a different destination to a sponsor caller. |
| Either token can be withdrawn independently | `single_preserves_other` preserves both the oracle slot and the residual escrow balance of the distinct, unselected token. `blocked_oracle_send` and `blocked_escrow_send` establish failure for a required send, and `failed_first_leg` and `failed_second_leg` lift either leg's failure to the batch. `failed_single_restores` covers an individually failed withdrawal. `independent_after_failed_batch` shows that any caller can subsequently deliver the supported, deliverable token to the sponsor from the restored state while preserving the other claim. The single-selector recipient theorem applies equally to this path. |
| Amounts on a successful leg | `max_withdrawal` proves that a uint256 slot releases its balance above the virtual sentinel, leaves 0 or 1 in the slot, and clears the observed escrow residual under the balance premises below. `single_success` and `both_success` identify the ordered transfer lists with amounts, including the absence of a transfer for a zero amount. |

## Proof boundary

This is a hand-translated source-level transition proof. The digest check
binds it to the reviewed Solidity snapshot. Solidity call context and
evaluation order, typed ABI calls, per-key storage updates, and EVM frame
rollback are semantic premises. The runner does not derive the projection from
compiler output or establish deployed bytecode equivalence.

The token balances in this projection belong to the withdrawing escrow. A redirect to a second escrow credits that recipient through the recorded transfers. The worked redirect checks both transfer amounts and preserves the withdrawing escrow’s collateral claim.

The model starts with a canonical, successfully started escrow and its two
distinct nonzero ERC20 addresses. The sponsor differs from the fresh escrow.
`Response` abstracts the two transfer acceptance checks and the balance read,
including cases where the selected token cannot be delivered. A successful
source-level payout fixes the calldata destination on each direct send. To
interpret the projected balances and amounts as economic delivery, assume
truthful balance reads, standard transfers of exactly the supplied amount, and
no interleaved effects that modify the modeled claims. In particular, the
pre-leg escrow balance equals the balance observed after the oracle's direct
send. Arbitrary token internals, cross-token side effects and independent
callback activity are outside that claim-frame result. The escrow has no
withdrawal reentrancy guard. A nested call to its public withdrawal selectors
still has its own caller and recipient checks.

Failure restores changes made within the failed withdrawal frame, including a
first leg that completed before the second leg reverted. It does not roll back
an earlier report settlement or dispute. The proof assumes a credit already
present and abstracts report eligibility, settlement callback behavior, oracle
solvency, gas and future availability of either token. OpenOracle keys credit
by account and token, with no report ID in the slot. The proof therefore
covers the escrow's aggregate credit and residual balance, which can include
unrelated credits or token donations, without attesting to their provenance.
