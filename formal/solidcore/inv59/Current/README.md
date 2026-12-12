# INV-59 payment correspondence at the Services cleanup

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Solidity baseline `6d939ad55a442a01d033d6b90f6d11e11f482f5a`. The Services changes entered at `a6fa932901`. The replay checks that subsequent trading changes lie outside the compiler-resolved imports of the Statoblast contracts.

Services has one writer to `pendingBurnCash`. Public `flushBurn(uint248)`
clears its decoded key before testing the saved amount. The mapping has no
initializer, and the fresh Services constructor only sets the pool authority.
The compiled source has no `_burn` member. The distinct Capital scalar keeps
its allocator credit in `_creditEarnings` and its clear in `flushBurn()`.

The private Services `_send` has exactly two resolved references.
`withdrawCapitalCash()` requires a positive caller-keyed assignment before
clearing it and pulling Settlement funding. `flushBurn(uint248)` returns
for a zero saved amount before pulling funding. In both paths the amount
sent is the same saved word used by the guard. The replay checks both
complete bodies and the forwarding helper. It also checks the assignment,
ledger marker, distinct ledger burn, and aggregate Settlement queue writers.
In-memory Solidity regressions remove each nonzero guard, replace the
zero clear with a positive write, and add an unguarded helper caller.
Each must fail its corresponding typed check.

`OpeningHistory` starts at projected Services construction. Construction
zeros this instance's burn mapping in logical storage. Committed clears
write zero to their decoded slot. Framed writes change slots outside this
mapping, combined effects run in order, and a reverted attempt restores
its input storage. `projected_history` derives the queue history by
induction over these operations. `positive_opening_impossible` rules out a
positive burn word at any key in such a history.

`installed_history` applies the result to the installation's Services
address and the exact opening storage at the payment checkpoint.
`public_services_flush` preserves that opening projection and emits an empty
transfer trace for every decoded universe key, including any key that has
never been touched. It needs no Capital registry entry at that key.

`capital_flush_retry` applies to a positive scalar on an installed
Capital ledger. Its assignment history starts with the freshly installed ledger
and the zero Services mapping entry for its address. Each timed credit adds
the same argument at the two writer sites. For resolution fees, Services
adds first. The intervening ledger checkpoint can post timed credits before
Capital adds the outer fee. `timed_difference` preserves the difference
between those independently read words during this interval. A withdrawal
from the selected ledger clears its marker and its caller-keyed assignment
before external delivery. Subsequent completed credits start from that
cleared pair, and a reverted enclosing call restores the entry pair. Writes
to other ledger keys frame the selected pair. At the observed retry input,
`assignment_equal` supplies the positive assignment from the local marker.
The trace projection must identify both words for the same installed ledger
and cover all preceding writes at the payment checkpoint.

The theorem derives the ordered funding trace and the terminal
ledger-to-burn payment. If funding succeeds and that terminal leg fails,
the modeled attempt has no result and commit restores the opening queues,
balances and empty trace. An eligible retry at a fresh checkpoint with the
restored queues and successful checked WETH sends commits the same trace once. It clears
the ledger scalar, leaves every Services burn key at zero, and establishes the
balance equation at every account.

The source-to-model interpretation uses Solidity zero-initialized storage,
ordinary call and delegatecall contexts, and transaction rollback. Applying
it to execution requires a projected storage history ending at the observed
payment checkpoint and the installation and runtime evidence specified by
InstalledPayments and Installation. The replay checks the source basis of
the projection. Chain history and runtime attestation are external inputs.

## Configured collateral at positive Capital burn

`ObservedBurn.classify` evaluates the public Capital burn projection using
separate token-call observations for Settlement funding, Services assignment,
and the terminal payment. Each required call checks code presence, call success,
optional boolean return, and both checked balance differences on its observed
sender and recipient. A missing required read fails the attempt. A zero
Settlement queue skips that funding leg. A zero local assignment skips both
funding legs. The final recipient is the fixed burn address.

`ObservedBurn.retry` restores the complete opening queue state and discards
tentative transfers if any required leg fails. When the necessary calls
subsequently pass from those restored queues, the theorem gives the ordered
receipts, the cleared local burn, and every neighboring assignment. The
fixture rejects the middle transfer after Settlement funding, then checks
a successful retry with all three amounts and a distinct ledger's allocation.

The observations describe the configured token's reported balances at the
actual calls. The theorem needs corresponding call observations and ordinary
transaction rollback. It assumes the same queue inputs at retry. Independent
callbacks that write these queues require their own history, and interpreting
reported balances as an external token's internal ledger requires evidence
about that token. The installed WETH theorem above supplies a concrete token
semantics for its covered case.

## Assigned withdrawal and intervening credits

`QueuePayments.classify_withdrawal` follows the public Services caller's
mapping lookup. A zero assignment reverts. For a positive assignment the
optional aggregate pull pays Services, then the assignment pays that caller.
Both transfers use the configured collateral observations. A successful
withdrawal clears only that caller's assignment. Other ledger assignments
retain the values they had at this withdrawal's entry.

`withdrawal_retry` and `burn_retry` allow new credits and changed funding
between the failed call and its retry. The failed frame restores the complete
entry queues. Up to the next successful consumption of the selected word,
`BeforeCollection` represents each checked credit at that word and each
committed write to a different logical slot. Reverted frames contribute no
writes. The writer census identifies the selected words as the Services
assignment for this caller and the Capital burn scalar for this ledger.
Induction derives that the retry amount includes the original pending amount.
A successful retry uses the later funding requirements and later neighbor
balances. The fixture starts with a failed withdrawal of 2, adds a credit
of 3, changes a neighbor's assignment to 9 and the Settlement queue to 5,
and checks the retry's two payments of 5 and the neighbor's 9.

These conclusions concern the selected call's writes. The projection of a
concrete retry must cover the committed intervening writes up to its entry.
Independent callbacks within a delivery require corresponding treatment of
their own storage effects. Token balance observations have the same scope as
in the configured collateral burn proof above.

## Credits during Services withdrawal

`WithdrawalCallbacks.saved_payment` covers committed assignment credits
during the aggregate Settlement transfer and during the final transfer from
Services. The caller receives the amount saved before its assignment was
cleared. At public return its assignment is the sum of new credits to that
key. Every other ledger retains its opening assignment plus its own new
credits. The proof sums only committed credits, including nested sequences.
The token observations contain the sender, recipient and saved amount used
at each required leg. If Settlement has nothing to send, the first callback
window is skipped.

The lock writer census and modifier body bind the interval from entry to
return. The only assignment clear is inside the guarded withdrawal.
A nested attempt therefore cannot clear an assignment before the outer
withdrawal returns. The other writers add checked timed or resolution fees
at the registered ledger key. A reverted subcall discards its descendants.
If a required delivery fails or a callback failure propagates, the enclosing
revert restores the entire opening assignment mapping. A symbolic fixture
pays 5 to the caller, keeps its new credit of 2 and a neighbor's new credit
of 3, and shows restoration when the final delivery is rejected. Applying
the fixture to a particular deployment requires that those credits actually
occur in its call history.

## Capital burn through callbacks and retry

Capital's independent reentry lock covers its positive public burn through
the final collateral send. The ledger reads its scalar and clears it before
calling Services. Checked additions of unassigned earnings are the sole
remaining writer to that ledger's burn scalar while this lock is held.
An independent ledger's burn does not write this ledger's scalar. The
`BurnCallbacks` projection tracks the addressed scalar, with separate
callback windows for Settlement funding, assignment delivery and burn delivery.
For this use of `Effect`, the blocked nested withdrawal denotes the nested
guarded flush on the selected ledger.

`paid_and_retained` reads the sender, recipient and amount from the executed
send receipts. The last receipt pays the original scalar to the burn address.
Any new burn balance is exactly the sum of committed credits during the
executed windows. `retry` composes failure at any required leg with a later
successful flush, including credits between calls and during the retry itself.
The first failure restores the opening burn and discards tentative receipts.
The retry pays the entire later opening burn to the same fixed address.

Together these arguments cover the literal queue ownership and destination
claims under ordinary canonical Solidity semantics. The mapping key for
either Services increment is the canonical ledger receiving that credit.
The sole Services assignment debit uses its immediate caller as both key and
recipient. Settlement's aggregate pull funds Services without clearing any
individual Services assignment. Fresh Services burn slots remain zero. For
Capital the final transfer uses the saved burn scalar. Solidity reverts the
entire enclosing call, including its descendants, on a propagated failure.
Retry requires the normal public guards, sufficient gas and resumed delivery.
Translating arbitrary deployed bytecode, token state and transaction records
into these source observations remains a separate refinement obligation.

## Binder scope and replay

| Historical binder | Current coverage |
| --- | --- |
| Base, Payout, ServiceWrites | The old unreachable private credit and redundant helper guard belong to the historical source snapshots. The current runner checks the new Services bodies, references and writer census, and imports the pinned accounting and payout logic. |
| Collection | Its declaration fingerprints and resolved credit consumers still match the current AST. The removed helper was outside its collection projection. |
| CanonicalDelivery, EntryReads, Installation | Installation edges, decoded entry fields and configured WETH checks are exercised on the current compiler inputs. The pinned Lean modules supply the executed payment model. |
| InstalledPayments | The pinned payment theorems and fixtures compose with the new history and capital retry theorems. The older positive Services fixture represents a hypothetical seed outside canonical history. |
| ClaimSettlement | The current AST is checked against its checkpoint, tree and owner-settlement bindings. The cleanup leaves those checked bodies and the claim delivery projection intact. Its separate Lean closure remains historical. |

The old runners inherit the historical compiler input pin and should be
used at their documented baselines. This replay checks the full Services
delta against the base proof. It checks the original three EscalationGame
changes through the Services revision, the subsequent trading changes, and
the later edits to four EscalationGame sources and their threshold harness.
The current compiler inputs include the subsequent nine-file interface cleanup.
The ledger lost an unused import. Its queue writers and the Services and
Settlement payment bodies are bound against the compiled source. Imported Lean and binder sources are pinned
at the merge revision. The compiler input audit covers the Solidity inputs
and their loader. A separate byte comparison checks the complete INV-59
catalogue entry against the merge revision and accepts edits to other entries.

```sh
python3 -B formal/solidcore/inv59/Current/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The catalogue check uses Chromium on PATH or the executable selected by `CHROMIUM`.
The runner uses Lean 4.36.0 and the pinned Linux x86-64 native solc 0.8.35.
It checks exact axiom reports across the focused Lean closure.

## Lean 4.36 axiom delta

Under Lean 4.36 four of the 163 theorems gain standard axioms. [axioms-4.28.txt](axioms-4.28.txt) is the recovered 4.28 report (digest `af959605…`, reproduced by the pinned 4.28 replay); `replay.py` pins the digest of [axioms-4.36.txt](axioms-4.36.txt).

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv58.Withdrawal.rejected_residual` | `propext` | `propext, Quot.sound` |
| `Inv59InstalledPayments.Examples.empty_services_burn` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv59InstalledPayments.Examples.origin_and_child` | `propext` | `propext, Classical.choice, Quot.sound` |
| `Inv59InstalledPayments.Examples.wrong_checkpoint` | `propext` | `propext, Classical.choice, Quot.sound` |

`rejected_residual` is the INV-58 delta described there. The examples reach `Classical.choice` through `Fin.instLinearOrderPackage` (`Init.Data.Fin.Package`) → `Std.LinearOrderPackage.ofLE` → `Classical.propDecidable`, and `Quot.sound` through `Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` → `forall_congr` → `funext`; `empty_services_burn` and `wrong_checkpoint` reach them through `origin_and_child`. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
