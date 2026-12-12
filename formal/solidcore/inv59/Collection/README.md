# INV-59 fee collection

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

From the repository root, with the existing Bun dependencies, native
solc 0.8.35 and Lean 4.36.0:

```sh
python3 formal/solidcore/inv59/Collection/replay.py --solc /path/to/solc --lean /path/to/lean
```

The replay uses the parent compiler-input check at baseline
`3cb143ecc5d02b4683f8d2639c0fa1993a699673`. It reads the parent
replay's compiler and AST utilities and builds only the Collection modules in
a temporary directory. It checks the source slices of the typed declarations
against `declarations.json` and checks production caller coverage using
resolved AST references. Test harness contracts are outside that census.

| Settlement caller | Consumer | Collection result on success |
| --- | --- | --- |
| `mint`, `redeem` | Services mint and redeem | Full amount to the ledger for the registered question's universe as timed credit |
| `checkpointQuestion`, `replaceFeeStream` | Services question checkpoint, either branch | Full amount to that universe's ledger as timed credit |
| `scheduleFinality` | Services finality callback | Pre-charge escrow to the same ledger as timed credit, and the book's returned resolution charge to its resolution vesting entry |
| `checkpointUniverse` | Services capital checkpoint | Full amount to the requested universe's ledger as timed credit |
| `setFeesEnabled` | Services activation and the optional capital checkpoint stop | Full amount to the requested universe's ledger as timed credit. The ensuing checkpoint reads the escrow again and credits its own collection |
| `sealUniverse` | Fork coordinator | Zero collected. A nonzero escrow fails the Services sender check |

`collect_success` proves that a successful collection drains the selected
book escrow, returns that exact amount and increases Settlement's custody
queue by the same amount. `each_timed_caller`,
`scheduleFinality_split` and `stop_then_checkpoint` prove the assignment
and ledger mirror increments and the amounts passed to each credit entry.
`owner_and_neighbors` gives the exact delta at the canonical ledger
address and a frame for every distinct address. Lookup and registration
bindings tie that address to the question's universe or to the universe
argument. `seal_collects_zero` covers the coordinator's discarded fee field
without assuming that the preceding freeze drained the book.

The proof is a handwritten source-level projection gated by the Solidity
compiler's AST. It takes the post-operation book escrow as input and models
checked storage arithmetic and successful calls under the installed
production wiring. The resolution split uses the escrow increment from
`_chargeFees` through `_escrowFees`; the amount computed by the pricing
routine is abstract. The capital lookup is stable across the split.
The deltas describe the writes and ledger entry calls attributable to
each collection. Independent checkpoint credits and other interleaved effects
are outside those deltas. The proof stops at the capital ledger's timed
earnings and resolution vesting entries. Downstream apportionment, vesting,
payout, token behavior and the eventual success of a fork seal are outside
this projection.

For the negative control the replay compiles a separate in-memory Solidity
variant with the timed-credit call removed from `_creditUniverse`.
It verifies the mutation footprint and projects the missing call into Lean.
The mint witness still drains 7 into Settlement custody and leaves the
canonical ledger at zero. Lean verifies the counterexample and rejects the
production proof against that projection.
