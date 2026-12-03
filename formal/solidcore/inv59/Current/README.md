# INV-59 payment correspondence at the Services cleanup

Solidity baseline `e70d2f1e866d99519be57d90fd6d5f44d357839a`. The Services changes entered at `a6fa932901`. The replay checks that subsequent trading changes lie outside the compiler-resolved imports of the Statoblast contracts.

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
Those game edits leave the Capital, Services and Settlement writers intact. Imported Lean and binder sources are pinned
at the merge revision. The compiler input audit covers the Solidity inputs
and their loader. A separate byte comparison checks the complete INV-59
catalogue entry against the merge revision and accepts edits to other entries.

```sh
python3 -B formal/solidcore/inv59/Current/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The catalogue check uses Chromium on PATH or the executable selected by `CHROMIUM`.
The runner uses Lean 4.28.0 and the pinned Linux x86-64 native solc 0.8.35.
It checks exact axiom reports across the focused Lean closure.
