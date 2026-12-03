# INV-11 packed branch-start readback

The proof targets `SecurityPoolForkCoordinator.startBranch(parent, outcome)`
at `817787ad72f1619008937566962181b7b76c538d`, on the first successful
`_start` arm that emits `BranchStarted`. The two operands are the native
child ID and the raw uint256 at `branches[child].parentCash` after migration
and the auction-or-burn path. This is the parent's cash share before any raised
cash goes into settlement at finalization.

`readback` takes the INV-12 first freeze and committed stream, and a packed
storage execution of the **same occurrence list**. It derives the event's
second operand as `C * k / K`, where `C` and positive `K` come from the
first freeze and `k` is the accumulated commitment of that native child.
It also identifies the pair of commitment and cash with published
`Inv11.run` on keyed exports.

## Source and storage

Replay checks the ordered solc AST for `startBranch`, `_freeze`, `_prepare`,
`_start`, and the lock. It resolves the emitted event and its cash member
declaration. It checks the migration and repair-auction edges and enumerates
the coordinator's direct writers of the tracked members. The published
ChoiceWrites replay also checks the native child route and the full checked
choose suffix, including the owner export, cash delta and import arguments.

The packed execution uses EVM mapping slots
`keccak256(pad32(key) ++ pad32(base)) + offset mod 2^256`. Solc supplies
the mapping keys, bases and offsets. The source's fork commitment and cash
are full words at offsets 1 and 2 of mapping 2. Its frozen flag is the low
byte of offset 7. The native child's chosen commitment and parent cash are
full words at offsets 3 and 4 of mapping 3. The prepared and started flags
occupy bytes 0 and 1 of branch offset 5.

The packed prefix starts from zero storage with framed effects, then writes
the same cash and commitment used by `FreezeInventory.freeze_inventory` and
the stream's seals. For a matching choice, the raw execution reads the
frozen words and the previous chosen word, adds the exported commitment,
and writes the chosen word and cumulative floor in source order. The
`JournalKeys` certificate makes a hit on the native child slot a choice from
the same source. Its scope includes the terminal query even when the child has no prior choices. The query leaves the write fold unchanged. Nonmatching occurrences and surrounding writes preserve the
four tracked words by address-level framing. The proof uses
`Stream.writes` to connect those occurrences to the successful checked
machine and `history_totals` to obtain the cumulative allocation.

At branch start the model evaluates the prepared row and frozen shortcut,
started flag and deadline, sets the started byte, applies the framed effects
of the remaining prefix, then reads the event operand from storage.
`startOperand` derives preservation across those writes. No observed operand
equality to the INV-11 fold is required. `groupedReadback` uses published
`Inv11.grouping` to floor once after summing keyed group subtotals.
`reorderedReadback` gives equal emitted operands for two admissible
executions of the same request with matching frozen words and permuted keyed
exports. It compares successful executions without requiring that every
permutation satisfy all source guards.

## Fixture and replay

The fixture uses the published INV-12 installed-cohort prefix through the
first positive delivery. Two alternative histories reach the same
choice deadline. One exports four units of commitment, and the other adds
a second owner's eight units to the same native key. The packed executor
reads cash 1 and 3 from that key at the two emit cuts, with frozen cash 5
and commitment 16. Both include a packed started-bit write, a migration flag
write and a framed branch auction write. They are alternative histories of
the branch's first start. A third start prepares the untouched child after freeze and reads zero with positive frozen commitment.

Use Lean 4.28.0, native solc `0.8.35+commit.47b9dedd` and the patched,
built Solidity Lean checkout described in
[CommittedAllocation](../../inv12/CommittedAllocation/README.md).

```sh
python3 -IB formal/solidcore/inv11/BranchStart/replay.py \
  --lean "$(command -v lean)" --solc "$(command -v solc)" --solidcore /path/to/solidcore
```

Replay extracts the published sources into scratch storage, rebuilds the
proof dependencies, compiles the new proof and fixture, and compares each
axiom report to its exact expected set. The readback, grouping, reordering
and fixture use `propext`, `Classical.choice` and `Quot.sound`. The elementary
framing, packed refinement and operand lemmas use only `propext`.

## Deployment premises

- The observed coordinator, pool, Zoltar, capital ledger, settlement and
  auction contracts are the canonical deployment. The published freeze,
  inventory, pending-bid and export/import observations apply, including
  inline freezes sharing their enclosing transaction's commit. The earliest
  successful source freeze supplies the cut. The pre-cut coordinator history
  covers deployment through that freeze and contains no request for this
  source. Every later committed writer is represented in timestamp order,
  including batch cut boundaries and frames for rolled-back effects.
- The packed execution is a projection of that coordinator account's actual
  SSTOREs. The named physical slots are distinct as required by the proof.
  At every occurrence the other SSTOREs, including preparation and
  unrelated choices, have the indicated disjoint footprints. Any updates
  omitted from the first freeze slice frame its projected words. Address
  separation is required for the concrete footprint, in addition to the
  finite native-key check. The projection preserves neighboring packed
  bytes and uses Solidity's uint widths and the published full-product
  `mulDiv` semantics.
- The terminal call is the public start at the observed time and request.
  Its lock, prepared parent binding, external dispatches, migration, token
  operations, reporter work and applicable auction or burn arm execute as
  observed. The packed stages and event correspond to that same call and
  outer commit. The fixture supplies projected writes for these stages,
  with physical deployment, target cash, backing and auction effects left
  as premises. The theorem covers pre-adjustment cash on a successful
  emitting start with positive frozen commitment.
