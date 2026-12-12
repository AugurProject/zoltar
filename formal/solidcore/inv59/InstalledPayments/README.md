# INV-59 installed public payments

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Baseline `9a866d6895`. This package closes the decoded installation-to-payment
joins for `withdrawCapitalCash()`, capital ledger `flushBurn()`, and Services
`flushBurn(uint248)`. The published installation package supplies the separate
child `claimEarnings(address)` join. The three payment selectors here have void
ABI returns. Lean records the nominal amount and recipient as observations.

`PaymentAt` combines the committed installation, checkpoint-specific runtime
correspondence, and addressed entry. All three routes use the installed
Services and Settlement for custody and select WETH balances at the installed
pool's configured token. The public route equations describe the entire
projected queue state and ordered payment trace.

| Entry | Selection and effects |
| --- | --- |
| Services assignment withdrawal | The effective caller supplies both the assignment key and the recipient. The selected assignment and the aggregate Settlement fee queue clear. Settlement sends its saved fees, when positive, to Services. Services sends the saved assignment to the caller. Neighbor assignments and ledger-local queues are preserved. |
| Capital ledger burn | The addressed clone must match the installed origin or child registry observation. Its scalar burn queue clears. A positive burn with a nonzero local Services marker clears that marker, funds the ledger from its Services assignment, and drains the aggregate Settlement fee queue through Services. The final send goes from the ledger to the pinned burn address. The other ledger's assignment, marker, and burn queue are preserved. A zero burn leaves funding untouched. |
| Services burn | The installed Services address receives the call. The calldata universe selects the mapping key, which Solidity permits even without a registered ledger for that universe. An empty flush preserves the entire projection and sends nothing. A hypothetical seeded positive flush clears the selected key, leaves other keys intact, funds Services from Settlement, and sends the saved burn amount from Services to the pinned burn address. |

`installed_delivery` gives the net balance equation at every account across
the full trace, including accounts serving on multiple legs, and preserves
balances outside the trace. `installed_failure_after_funding` derives
rollback when a final send fails after tentative funding.
`installed_retry_at` checks the same installed history at a fresh checkpoint
with its own runtime correspondence. If the restored queue projection
matches and all sends succeed on the retry's opening balances, the retry
delivers the same saved amounts once. The result is conditional on eligible
re-entry, unchanged projected queues and successful delivery. A positive
ledger burn with a nonzero Services marker requires a nonzero assignment
because its nested Services withdrawal enforces that check.

The checked writer census finds one private Services burn credit function
with no resolved caller. Fresh Services storage starts at zero and the only
reachable writer clears a selected universe key. `ServicesBurnHistory`
projects those changes, with unchanged steps elided.
`reachable_services_burn` derives zero delivery for every selected universe.
The positive Services fixture seeds a queue to check the conditional body
and retry behavior and proves that seed is outside the projected canonical
history.

## Independent execution and runtime attestation

- Authenticate the committed pool creation and setup, origin registration,
  and child preparation through each execution checkpoint. Bind chain ID,
  creation block and transaction hashes, CREATE trace index, pool address,
  and checkpoint block hash, transaction index, and execution step. Check
  the decoded caller, receiver, CREATE results, initializers, child universe
  lookup, and registry observations in that history. The installed-payment
  relation checks these decoded inputs through the published installation
  projection.
- Independently instantiate the reference runtime images with authenticated
  constructor values, immutables and linking. Verify the executing pool,
  Services, Settlement, ledger clone and implementation, the installed
  index and its authority, and other dependencies used by installation.
  Verify Settlement's Services authorization and collateral configuration,
  the Services-to-pool bindings, and the ledger clone's exact target and
  suffix. Check that the *configured* collateral at the same checkpoint has
  the exact WETH9 runtime compiled by replay. The full installation runtime
  and creation boundary is described in the [installation package](../Installation/README.md).
- Authenticate the effective caller, public target, selector and decoded ABI
  argument from the same call frame. For ledger burn, prove that execution
  forwarded to the implementation in the addressed clone's storage context.
  Establish successful entry guards for the applicable frame and nested
  funding calls. Authenticate the checkpoint words from the actual
  instances, including the selected assignment or burn word, local
  Services marker where read, and Settlement's fee queue. Authenticate
  the opening balance map of the configured WETH instance at that cut.
  The state projection uses logical storage keys and assumes correct
  Solidity slot decoding and coherent values from that execution step.
- For a persisted effect, establish trace correspondence, sufficient gas and
  successful return through the enclosing transaction. For failure,
  establish ordinary EVM atomicity across the attempted legs. Authenticate
  temporal ordering of the distinct execution checkpoints, retry eligibility, unchanged projected queues, runtime and new balance
  evidence at the retry cut. Establish zero-initialized Services storage and
  follow the checked writer domain for canonical Services reachability.
  These obligations cover live-state provenance, committed state and
  out-of-projection execution effects such as guard writes and events.

The Lean proofs check a handwritten, source-bound projection with synthetic
fixtures. The replay performs no chain queries or runtime attestation.

## Focused replay

```sh
python3 formal/solidcore/inv59/InstalledPayments/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The runner uses the pinned Linux x86-64 ELF solc
`0.8.35+commit.47b9dedd` and Lean 4.36.0. It checks the typed source,
selector and writer bindings and compiles the exact WETH runtime with the
repository compiler profile. It compiles the proof dependency closure in a
temporary directory. The axiom audit checks local theorem coverage, the
standard Lean axiom allowlist and the exact ordered reports for the full
closure.

## Lean 4.36 axiom delta

Under Lean 4.36 four of the 136 theorems gain standard axioms. [axioms-4.28.txt](axioms-4.28.txt) is the recovered 4.28 report (digest `8466140b…`, reproduced by the pinned 4.28 replay); `replay.py` pins the digest of [axioms-4.36.txt](axioms-4.36.txt). These are the deltas described for [INV-59 Current](../Current/README.md).

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv58.Withdrawal.rejected_residual` | `propext` | `propext, Quot.sound` |
| `Inv59InstalledPayments.Examples.empty_services_burn` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv59InstalledPayments.Examples.origin_and_child` | `propext` | `propext, Classical.choice, Quot.sound` |
| `Inv59InstalledPayments.Examples.wrong_checkpoint` | `propext` | `propext, Classical.choice, Quot.sound` |

`rejected_residual` is the INV-58 delta; the examples reach `Classical.choice` through `Fin.instLinearOrderPackage` (`Init.Data.Fin.Package`) and `Quot.sound` through `Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` → `funext`. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
