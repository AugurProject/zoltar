# INV-14 recovery writes

This refinement uses the literal INV-14 property in the catalogue and the published
`Inv14.lean` proof as they appear at main `4e35331bccf864d51559617cd82986ab517b20bc`.

| Solidity operands | Lean correspondence |
| --- | --- |
| `TokenId.getTokenId(sourceUniverse, BinaryOutcomes.BinaryOutcome(outcome))` | `key` packs the 248-bit universe and one-byte outcome and pairs the ID with the holder. `key_packing` proves the packed value fits uint256. `key_eq` separates outcomes, universes, and holders. `NUM_OUTCOMES` and the enum give Invalid, Yes, No in that order. |
| `balanceOf(holder, id)` and `sourceAccounts[id][holder]` | `readAccount` takes the balance from the ERC1155 balance map and the spent, credit and lock fields from the ShareToken account map. |
| `_spendSecurityPoolRecoveryRights` | `debit` writes only the reduced credit when credit covers the amount. Otherwise it checks cumulative spent against the source balance and emits ordered writes clearing credit, updating spent, and setting the lock. `debit_effect` refines the published `spend` on these writes and frames other account keys. |
| `_spendSecurityPoolRecoveryRights(id, msg.sender, amount, …)` followed by `sourceAccounts[id][recipient].recoveryCredits += amount` | `transferAllWrites` skips zero amounts and applies each debit before reading and crediting the distinct recipient. `transfer_all_refines` composes over all three iterations. `forwarded_at_keys` composes successive successful calls at the intermediate holder's concrete key, including any pre-existing credits. Receipt leaves the lock unchanged. Only the excess over available credits detaches shares. |
| `_spendSecurityPoolRecoveryRights(id, holder, amountAttoShares, …)` and `recoveredCompleteSetShares[sourceUniverse][holder]` | `consumeWrites` runs the three debits on successive stores and writes the checked counter last. The coordinator passes its external `msg.sender` as `holder`, and the token sees the coordinator as its caller. `consume_refines` joins the write sequence to the published three-outcome model. `consumed_at_keys` applies `consume_spec` and `consume_live_view` to the committed store. |
| `migratedShareAmountAttoShares[fromId][targetUniverseId][msg.sender]` and `TokenId.getChildId(fromId, targetUniverseId)` | `commit_frame` preserves the full migration and ERC1155 balance maps. This preserves existing child shares at the child ID and the migration guard that the materialized amount is at most the source balance. When the guard passes, the remaining entitlement is their difference. An excess still rejects migration after the writes. |

## Execution assumptions

- The projection covers one ShareToken instance and its logical Solidity mappings. The source binding checks compiler AST statement operands and order for the two recovery entrypoints and the debit helper. The checked source digests pin the remaining manual correspondences, including token ID packing, mapping definitions, migration, authority, and coordinator arguments. The Lean journal models logical source assignments. Its entries represent writes even if the assigned value equals the previous value.
- The operation starts with ABI-width values and decoded storage fields. Every modeled stored amount and call amount fits uint256. The proof uses natural arithmetic. In the source-backed branch, checked addition overflow cannot pass the subsequent bound against a uint256 source balance. That branch also needs a valid `balanceOf` read, including a nonzero holder. Recipient credit addition and the final recovery counter have explicit uint256 bounds. The view corollary requires a nonzero holder for both ERC1155 balance reads, including credit-only debits, and assumes reachable source accounts and readable pre-state rights sums.
- The Boolean inputs represent successful canonical-source and live-book checks, and, for consumption, a caller matching the returned fork controller. The consumption view corollary uses the same eligible source at both observation points. Call return values, settlement snapshots, timing and gas are execution premises. The token writes run without interleaved writes to the projected storage. A failed operation yields no committed journal under EVM rollback, including a successful token subcall if its enclosing transaction later reverts.
- The frame is scoped to the recovery token operations. Extending it to an enclosing coordinator transaction requires that its other work and any collateral callback leave the projected maps alone. Cash payout, bytecode execution, and storage-slot hashing are outside this source-level proof.

## Replay

From the repository root, use Python 3.9+, Lean 4.36.0 and native solc 0.8.39 commit `ce47f2c8`, which compiles the OpenOracle sources at the main 0.8.39 pragma.

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 \
  python3 -I -B formal/solidcore/inv14/RightsWrites/replay.py
```

The replay checks the literal catalogue entry, checks SHA-256 digests of the published proof and the imported Solidity source closure, and runs the solc frontend in a temporary directory. It applies the published replay's OpenOracle pragma adjustment in memory where relevant. It builds the published Lean module from source into a temporary import directory, checks the refinement with warnings as errors, and audits the named theorem axioms. The Lean examples check the exact mixed debit order, third-outcome failure, late counter overflow and credit-only forwarding. Git metadata, cached proof artifacts, Bun, and historical test suites are unnecessary.
