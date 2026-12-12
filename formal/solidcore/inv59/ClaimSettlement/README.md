# INV-59 installed claim settlement

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Baseline `f5c67d2133ab35c577a0677bf2836e6d10301af3`.

`installed_claim` derives `committedClaim` from opening storage and the
source-ordered accounting, settlement and delivery steps. It composes
INV-59 EntryReads with Installation's `corresponding_claim`. It binds the addressed
child ledger, caller, recipient, checkpoint, and installed index before
delivering collateral. Only a ledger self-call with a nonzero
`reportOwner` selects that override. The same owner supplies the position
pointer, receives the settlement credits, and has the resulting fee word
cleared.

- The checkpoint applies any stale-price stop collection, then the
  holding-fee collection, then one allocation of the combined purchase and
  resolution vesting returns. Timed collections increase Settlement's fee
  queue, the addressed Services assignment, and the ledger's local
  service marker by the same amount. Each allocation applies the index's
  tag additions and credits the corresponding unassigned amount to the
  ledger's burn queue. An importing or recursive checkpoint takes the
  early-return branch.
- The addressed index's position mapping selects the node in its root.
  INV-22 `IndexFees.book` combines existing and newly credited tags before
  applying the floor share and exact right remainder. `prepared_touch_word`
  proves that root-first touch yields the selected word supplied to
  settlement, with a unique, uint128-sized credit. Touch preserves the
  effective book, including sibling entitlements. A fully retired node
  is detached after its path is pushed. Its singleton touch reads the
  accrued stored fee from `Opening.detached`. Fresh credits address the
  live allocation forest.
- INV-64 DepositRead performs the index claim and checked ledger
  accounting. `settlement_writes` gives the owner fee credit, free REP
  credit, total-free increase, retirement-cash debit, claimed flag and
  pointer from that one settlement. First retirement releases REP once.
  A previously claimed retired position can still pay fees and releases
  zero REP. Both retired paths clear the pointer. A live position with
  positive commitment retains its pointer and principal. A zero pointer
  skips index settlement and pays the existing owner fee word, if any.
- The inherited EntryReads interpreter uses the original pointer to read
  the selected leaf. `finishQueues` commits the pointer from the same
  settlement. `retained_frames` and `payout_frames` give the keyed REP,
  pointer, owner-fee, leaf-fee, and assignment frames. Leaf fee frames are
  over effective entitlements after checkpointing. Raw sibling tags and
  health tags can change during touch. The funding and terminal token
  trace uses the same Ledger, Services, Settlement, recipient and
  configured collateral as Installation. Using `settlement_writes`,
  `installed_claim` gives the owner free REP, total free REP, retirement
  cash, and selected position's claimed flag in the same committed result
  as the queues, pointer, balances and trace. A zero amount uses an empty
  trace. A positive amount with a nonzero service marker requires a
  nonzero Services assignment.

## Execution evidence

Use independently authenticated installation and runtime provenance as
specified by Installation. The opening words, cash, position metadata,
forest and root membership must come from the same addressed ledger and
installed index at the claim's opening checkpoint. The decoded Solidity
types constrain the opening fields. The projection uses distinct leaf
node identities, valid parent paths and the source subtree commitment
weights. Bind the retirement metadata and claimed flag to the same
position ID. Authenticate the detached node's zero parent, stored fee,
and absence from all allocation roots. The projection tracks amounts and
flags through the local settlement, with tree paths and health tags
supplying touch correspondence.

Authenticate the real checkpoint branches, both timed collection
returns, both stream vesting returns, and the proportional allocator's
ordered root/path tag additions and unassigned return for each credit.
These are the remaining service book, time, demand and allocation
observations. The model executes their checked queue and fee-tag effects
and computes the touched fee from those effects. Applying the theorem to
a transaction still requires successful entry/initialization and
reentrancy guards, the bound lifecycle delegatecall, authorized callback
and index calls, and successful concrete touch including its depth,
arithmetic, child tag and health-tag constraints. Recipient and adapter
eligibility and the local checked REP and fee writes are evaluated by
`prepare`.

Use the exact installed WETH9 runtime and opening balances from the
same call. The checkpoint and index settlement preserve those token
balances. Delivery is evaluated by the existing canonical WETH
interpreter, with actual call success, sufficient balances, checked
deltas and enclosing transaction commit required for persistence. The
model's `none` delivery yields no committed settlement, queues or
token trace. Restoration of tentative
checkpoint and settlement writes follows from outer EVM transaction
atomicity. The package checks Solidity source correspondence and the
decoded projection. It does not derive chain reachability, external
book returns or whole-transaction bytecode refinement.

## Replay

```sh
python3 -B formal/solidcore/inv59/ClaimSettlement/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The runner uses native solc 0.8.35 and Lean 4.36.0, pins imported proof
sources, checks the exact WETH runtime and audits exact axiom sets for
every local theorem. The first-retirement fixture pays a detached leaf's
8 accrued fee units plus 2 owner fee units, with all 16 fresh checkpoint
fee units going to a live leaf. The public application commits three WETH
legs and releases 7 REP, taking owner free REP from 3 to 10 and ledger
total free REP from 10 to 17. It debits retirement cash from 7 to 0,
sets the claimed flag, and clears the pointer. The underfunded WETH
fixture applies the same public theorem and yields no committed
settlement. The first two positions receive leaves 1 and 2, then insertion allocates branch 3. The live fixture splits 19 units across weights 1 and 2. The left leaf adds 6 to its accrued 2 and the right receives the remaining 13. The already-claimed example is synthetic because its
opening pointer still names the previously claimed leaf. Other fixtures
cover the zero pointer, external caller, and failed settlement guards.

## Lean 4.36 axiom delta

Under Lean 4.36 one fixture report gains two axioms; `replay.py` pins exactly the larger set.

| Declaration | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv59ClaimSettlement.Examples.installed` (private) | `propext` | `propext, Classical.choice, Quot.sound` |

`ClaimExamples.lean` is unchanged, so the statement and proof are the same; the fixture closes its fields with `rfl` and `decide`. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies) and finds both new axioms in Lean 4.36 core:

- `Classical.choice`: `Fin.instLinearOrderPackage` [Init.Data.Fin.Package] → `Std.LinearOrderPackage.ofLE` [Init.Data.Order.PackageFactories] → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` [Init.Data.Order.Lemmas] → `Classical.propDecidable` [Init.Classical] → `Classical.choice`.
- `Quot.sound`: `Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` [Init.Data.Order.LemmasExtra] → `forall_congr` [Init.SimpLemmas] → `funext` → `Quot.sound`.

Every other theorem and fixture keeps its exact Lean 4.28 set. Lean 4.36 also wraps long axiom lists across lines; the shared report parser in `../ServiceWrites/replay.py` rejoins them before matching.
