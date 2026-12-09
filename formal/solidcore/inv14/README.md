# INV-14 Transferable recovery rights

This proof covers the current [INV-14 catalogue entry](../../../docs/reference/invariants.html#inv-14) at main `4e35331bccf864d51559617cd82986ab517b20bc`.

## Reproduce

From the repository root, use Python 3.9 or later, Lean 4.36.0 and native solc 0.8.39 (commit `ce47f2c8`).

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 python3 -I -B formal/solidcore/inv14/check.py
```

[check.py](check.py) extracts the exact property text from the live HTML entry, normalizing rendered whitespace. It checks the raw audited Solidity files against the pinned Git blobs, recompiles four contracts with the main compiler profile, optimizer and EVM settings, and compares SHA-256 digests of the creation bytecode and deployed bytecode templates with [fixtures.json](fixtures.json). It runs [Inv14.lean](Inv14.lean) with warnings as errors and checks each named axiom report against Lean's standard axiom allowlist. It requires the Git baseline object locally and writes no build outputs to the checkout.

The existing EVM fixtures exercise rollback, credit-only forwarding by a holder with its own shares, the source share lock, burn guards, repeat consumption, and migration into distinct children. The coordinator, book, and redemption tests exercise the production authority route, exact finality cutoff, and finalized-source rejection. Run them with the repository's Bun and Anvil setup.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts solidity/ts/tests/statoblast/shareTokenSecurityPoolRecovery.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'floor-backed settlement units preserve neutral recovery|already final floor-backed questions|unchosen cash is recoverable once|split holders combine only their recovery rights|zero-unit final claims stay in the source|fork recovery eligibility preserves exact cutoffs' \
  solidity/ts/tests/statoblast/securityPoolForkCoordinator.test.ts \
  solidity/ts/tests/statoblast/securityPoolSettlementBook.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'a question finalized before another question forks cannot detach recovery rights' \
  solidity/ts/tests/statoblast/securityPoolRedemption.test.ts
```

## Source correspondence

| Lean entrypoint | Solidity correspondence |
| --- | --- |
| `rights_view`, `eligible_rights_view` | `ShareToken.balanceOfSecurityPoolRecoveryRights` reads `ERC1155._balances` through `balanceOf` and subtracts `recoverySourceSpent` before adding `recoveryCredits`. `_liveRecoveryAuthority` checks the canonical source, its fork time and, through `source.securityPool()`, the live right from `SecurityPoolSettlementBook.hasLiveForkRecoveryRight`. The latter evaluates the sealed book clock or the supplied fork clock, frozen book ID, outcome supply and inclusive finality comparisons. |
| `writer_valid`, `reachable_valid` | The default account is zero and unlocked. `_spendSecurityPoolRecoveryRights` is the sole writer of spent and sets the lock on source-backed spending. The same helper debits credits, and `transferSecurityPoolRecoveryRights` is their sole increment. `migrate` can set the lock independently and writes materialization and child balances. There is no lock reset. |
| `writer_valid`, `reachable_valid` | All ERC1155 balance increases come from minting or receiving shares. `_burn` and `_burnBatch` call `_requireUnseparatedBurn` before the inherited debits. At zero spent the inherited checked subtraction alone gives the bound. The sole batch burn caller, `burnCompleteSets`, uses three distinct IDs, so each checked debit applies once per key. A transfer requires the sender to be unlocked in both singleton and batch overrides, so its spent is zero. Duplicate IDs in a transfer batch can repeat the debit subject to ERC1155's checked subtraction. A self-transfer has a debit and credit at the same key. All inherited receiver callbacks run after these writes. |
| `token_id_injective` | `TokenId.getTokenId` packs the 248-bit universe and one-byte outcome. `Constants.NUM_OUTCOMES` and `BinaryOutcomes` select exactly Invalid, Yes and No; a distinct child universe has distinct token IDs. |
| `spend_spec`, `transfer_spec`, `forwarding_spec` | A nonzero transfer iteration spends sender credits first and adds the amount to the distinct recipient's credits. Receipt leaves the recipient's lock alone. A later transfer by that recipient uses the sum of their old and incoming credits before detaching any of their own shares. The zero transfer iteration writes nothing. |
| `consume_spec`, `consume_live_view` | `consumeSecurityPoolRecoveryCompleteSets` calls the spend helper once per outcome after the live-authority and nonzero checks, then increments the cumulative counter. Each right decreases by exactly the same amount. All token balances and migration records are framed, so the remaining per-child materialization amount, source balance minus already materialized, is unchanged as well. `recoverUnchosenCash` calls the token as fork controller with the external caller as holder. |

Main changed the token's authorization but not its rights writers.
`registerQuestionLedger` lets only the creating security pool factory register one
canonical ledger per universe, and only that ledger can mint or burn the universe's
shares. The old authorization list is gone, and so is ERC1155's per-token supply.
Migration no longer requires the target pool's parent link. None of these writes the
spent, credit or lock fields, and the burn and transfer guards above are unchanged.

## Assumptions and proof boundary

- The Solidity-to-Lean correspondence is a manual audit of the pinned implementation. Solc bytecode fingerprints bind the compiled fixtures to this audit. Lean proves the projected transitions and their consequences.
- The projection covers storage initialized by the ShareToken constructor/defaults and reached through the audited contract paths. Each account is keyed by token ID and holder. Each successful balance write, including a write during a receiver callback, must follow the same writer rules. The two recovery functions perform no receiver callback. A reverting transaction rolls back intermediate writes.
- On successful Solidity paths, inputs and stored numeric fields fit their declared types. Addition to spent can succeed under its balance guard only when the sum fits the same uint256 bound as the balance. The Lean wrappers model overflow of the recipient credit and cumulative counters. Successful live view evaluation additionally requires the displayed sum to fit uint256. For successful consumption with a readable pre-state, the theorem derives readability of the post-state from the decrease.
- The live/authority conditions are projections of successful canonical pool, settlement and coordinator lookups. The model uses the book predicate on returned fields. Resolution and construction of the settlement snapshot, external call success, transaction gas, and cash payout arithmetic are outside the Lean transition proof. The holder is nonzero for successful balance reads, the transfer recipient differs from the sender and is nonzero, and the same eligibility applies to the views immediately before and after the token call.
