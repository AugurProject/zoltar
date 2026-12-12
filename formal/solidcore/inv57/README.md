# INV-57 — Authorization namespaces

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc` (originally `de4776bf54`). The
[catalogue](../../../docs/reference/invariants.html#inv-57) requires token-local
and authorizer-local ERC-3009 keys, consumption by transfer, receive and
cancellation, preservation of the permit counter, independent use of the same
ID by different holders, an inclusive permit deadline and an exclusive
authorization window.

## Reproduce

Run from the repository root with Python 3 and Lean 4.36.0.

```sh
python3 formal/solidcore/inv57/replay.py --lean /path/to/lean
```

The runner checks the source digests and the digest of the INV-57 catalogue entry, then checks the Lean module
and the axiom reports for its 15 theorems. It uses only Lean's standard library
and the pinned source files in this checkout. It writes no build outputs.

## Production correspondence

- `ReputationToken` inherits `ERC20Authorization` and uses its entry points and
  the inherited ERC-20 continuations. `_authorizationStorage` binds the
  struct to a fixed base slot within the executing token's storage. The typed
  member `authorizationStates` indexes first by authorizer address and then by
  bytes32 ID. The separate `nonces` member indexes by owner address and stores
  a uint256. The two getters read those same members. This yields the model's
  `AuthorizationKey` and `PermitKey`.
  [ReputationToken.sol](../../../solidity/contracts/ReputationToken.sol#L8),
  [ERC20Authorization.sol](../../../solidity/contracts/vendor/authorization/ERC20Authorization.sol#L14)
- Transfer forwards `from` and `nonce` to the private helper. Receive first
  requires `to == msg.sender` and then forwards the same fields. The helper
  checks `validAfter < block.timestamp < validBefore` using two strict
  comparisons. It checks the bit at `[from][nonce]`, verifies the signer,
  sets the bit, emits the event and calls `_transfer`. Cancellation instead
  checks and sets `[authorizer][nonce]` with the cancellation signature.
  It has no time or balance requirement. The selector-specific typehashes
  affect digest verification while the three selectors share the same bit.
  [ERC20Authorization.sol](../../../solidity/contracts/vendor/authorization/ERC20Authorization.sol#L42)
- Permit checks `block.timestamp <= deadline`, post-increments the owner's
  counter with Solidity's checked arithmetic, verifies the signature over the
  pre-increment nonce and calls `_approve`. A successful permit updates only
  that counter within the projected authorization state. The concrete
  ERC-20 continuations touch balances, supply or allowances and have no
  external callback. The signature library hashes the typed data with a
  domain that includes chain ID and the executing token address, and checks
  the result of the recovery precompile.
  [ERC20Authorization.sol](../../../solidity/contracts/vendor/authorization/ERC20Authorization.sol#L25),
  [ERC20.sol](../../../solidity/contracts/ERC20.sol#L163),
  [ERC20.sol](../../../solidity/contracts/ERC20.sol#L255),
  [AuthorizationSignatures.sol](../../../solidity/contracts/vendor/authorization/AuthorizationSignatures.sol#L11)

## Checked claims

| Clause | Lean result |
| --- | --- |
| Transfer, receive and cancellation consume the same namespace | `consumes_key` establishes a false-to-true change at the selected key for every selector. `consumed_blocks_any_selector` rules out another successful consumption of that key by any of the three. |
| Token and authorizer scope | `preserves_other_key` preserves every distinct tuple, and `token_scope` specializes it to any other token, including the same authorizer and ID. `different_authorizers_independent` preserves the second holder's eligibility for fixed local success premises. `both_holders_consume_same_id` yields a second successful projected step and shows both bits set, including when both calls target the same token. |
| Permit counter independence | `permit_counter_frame` preserves the entire counter function across each ERC-3009 step. `permit_preserves_authorizations` proves the converse frame for permit. |
| Inclusive permit deadline | `permit_deadline` characterizes eligible timestamps by `now ≤ deadline` when the counter can increment and signature and approval succeed. `permit_at_deadline` instantiates equality. |
| Exclusive authorization window | `transfer_window` and `receive_window` characterize timestamp eligibility with all other requirements supplied. The boundary theorems exclude both endpoint equalities. `cancellation_ignores_time` states the separate cancellation conditions. |

## Proof scope

The transition relation is a manual projection of the pinned Solidity sources.
The source correspondence above supplies the bridge from successful calls to
the Lean relations. Addresses, timestamps, counters and IDs have the production
widths. State is canonical typed storage on one chain, with distinct contract
instances and logical mapping keys interpreted according to their Solidity
types. Raw slot aliasing, arbitrary storage rewrites and compiler or bytecode
equivalence are outside this model.

Signature acceptance means the production typed digest and signer checks
succeed for the specific call and its input state. Transfer and approval
success represent the corresponding concrete ERC-20 continuation succeeding
in that call's actual pre-state. In the two-holder result these premises must
hold for each call in sequence. The theorem isolates namespace eligibility
from other state changes such as a prior transfer changing the second holder's
balance. Failed calls have no successful step. The proof uses normal revert
semantics for any writes before a failing check or continuation. The token
scope result concerns storage keys. It makes no cryptographic claim about
signature forgery or hash collisions.
