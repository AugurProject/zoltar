# INV-11 committed choice writes

This proof connects the coordinator's post-`exportChoice` body at
`4fcfefef47760a989745423f0fa8c5d182ebbcfd` to the INV-11 journal. The starting
state is the coordinator storage view at the export return. The replay compiles
the pinned Solidity inputs and translates the complete ordered suffix from
solc's statement spans. It checks the prefix call operands, the declarations
resolved for export, import and three-argument `Math.mulDiv`, and the native
child key route through `_prepare` and `UniverseIds.child`. Unknown, missing,
reordered or added statements fail the translation.

| Mapping and key | Base slot | Field and offset in the mapped struct |
| --- | ---: | --- |
| `branches[child]` | 3 | `chosenBacking` +2, `chosenCommitment` +3, `parentCash` +4 |
| `forks[source]` | 2 | `commitment` +1, `cash` +2, `assignedCash` +4 |
| `choices[source][msg.sender]` | 4 | `outcome` +0, `recorded` +1 (byte 0) |

The slot numbers and field types come from solc's storage layout. The Lean
translation uses named mapping operations. It saves the old `parentCash`,
writes backing and commitment using the returned INV-12 owner payload, reads
the updated commitment for the full-product quotient, and adds the checked
difference to source `assignedCash`. It writes the marker before supplying the
prepared child, same sender, entire exported position and exported target to
the import receipt. A successful receipt and suffix completion publish the new
view. `success` derives the resulting view, the subtraction bound, and the
receipt's operands. The theorem quantifies over the starting storage and call.

`export_link` identifies the emitted journal choice with INV-12
ExportInventory's owner event. `history_refines` lifts suffix execution to a
fold over committed journal entries from zero. `history_owners` derives the
per-source owner uniqueness needed by GrossShare from marker freshness and
persistence. `history_totals` uses JournalKeys' scope certificate to obtain
cumulative backing and commitment at the prepared child key, the cumulative
gross floor, agreement with INV-11, and source assigned cash as a sum of the
gross floors over distinct chosen keys. Same-source key reuse and interleaving
are allowed. The translated A–B–A fixture uses distinct owners and checks the
intermediate totals, final marker values and full import operands. The second
A choice replaces its gross contribution of 1 with 3, giving assigned cash 4.

## Execution and physical premises

- The typed mapping view corresponds to this coordinator's actual storage.
  Physical separation of its accessed words and preservation of neighboring
  bytes in the marker word are premises. JournalKeys checks cross-source
  separation for the observed native child keys and queried scope.
- Each qualifying prefix completes `_freeze`, deadline and freshness checks,
  preparation and parent export on the canonical pool. Its returned child is
  the native key, the frozen words agree with the source seal, and the ledger
  export satisfies INV-12 ExportInventory's ordinary-owner read premises.
  The target is the second value of the same export return.
- The arithmetic model uses Solidity checked word addition and subtraction.
  The quotient fit test is equivalent to the vendored high-limb check for a
  positive denominator. Correspondence of the vendored full-precision
  implementation to the floor quotient is a library semantics premise here.
- The import receipt represents successful execution on the child ledger
  selected by `capitalLedger(child)`. The external dispatch, delegate call,
  child ledger effects, gas, event emission and transaction commit or rollback
  are execution premises. A failed receipt gives no committed view in Lean.
- Tracked words start at zero and the history includes each committed
  qualifying choice. Prefixes and other operations frame the tracked words
  between cuts. Frozen cash and commitment remain stable for the source.
  Under these premises, the proof derives the counters and cash at every
  committed prefix from writes. Funding after branch start is outside this cut.

## Focused replay

```sh
python3 formal/solidcore/inv11/ChoiceWrites/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 \
  --solidcore /tmp/i50-final-apply
```

The replay uses a temporary build, compiles the necessary published proof
imports, and checks exact axiom reports for the new theorems and fixtures.
