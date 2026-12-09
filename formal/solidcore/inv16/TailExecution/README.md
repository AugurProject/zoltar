# INV-16 zero-arm execution at 7c7d5dd739

> **Historical on main `4e35331bcc`.** This runner is not ported: it replays the IR of `_prepare`'s tail at `7c7d5dd739` with the root field at byte 23 (bit 184); main packs it at byte 22 (bit 176) and changed the tail's setup prefix. The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

`ZeroExecution.reached` joins three observations from a successful zero arm.
The checked source-ordered setter runs on the post-setup coordinator store,
its coalesced writes give the setter return cut, and the final packed
store reads the child word at that cut and installs the returned root. The
zero getter is a separate premise. Lean derives the successful
`FirstFixExecution.prepare` equation. `onZero` packages its result and the
physical separation into the zero field of `PrepareHistory.TailCut`.
`zeroTailCut` supplies the whole record for a known-zero invocation because
the hit field's guard is contradictory at that same cut.

`freshPublic` applies `NativePrepare.committedPreparation` to that derived
tail. It uses the setup frame and the zero read to establish absence in the
parent lineage. At the final represented state the child reads the new
proposal, and every previously registered branch still returns its prior
public value for every query. `TailExecutionExamples.lean` checks the fresh
Invalid insertion into an initially empty map, including the coalesced
slot footprint, preserved packed neighbors, and the retained
parent's absent read. The fixture starts from a seeded coordinator
projection and checks concrete reads and finite slot comparisons.

## Physical scope

The bounded part of setter separation covers the two counters, the
post-setter live rows and the setter's `MayWrite` tags. The write tags
range over the node counter, the fresh rows and, only when allocating an
index, the index counter and the slot for the selected question. Comparisons
exclude the same logical tag so repeated stores are allowed. Retained roots
and setup words are compared with the exact executed writes and the
publication slot where required. These checks do not require global
injectivity of the slot hash.

The index part of setter separation still quantifies over every 256-bit
query, except the same logical writer tag. Child root assignment also
requires separation from every index query through `AssignmentSeparate.indices`.
The setup certificate's `Separate.indices` and the entry and continuation
`Frame.index` likewise retain the all-query obligations. Comparing allocated
or observed keys is sufficient for the fixture's concrete observations.
The symbolic theorem requires the full premises because `StorageRep` and
the retained public read quantify over every query.

## Remaining source premises

The source projection must authenticate the fresh call, native history,
token and question operands, and successful setup and commit cuts. It must
establish the source-ordered checked setter run and equality of the observed
and modeled stores at setter return. For each links word the model coalesces
the emitted left, right and bit updates at byte offsets 0, 8 and 16 into
one write. The fixture compares the complete seeded word after these three
updates with `replaceLinks`, including its upper 112 bits. The packed root
publication must read that return-cut store on the same coordinator account. It must also supply the physical
separation, initial and entry representation, and continuation frame up to
the public read. The native-key and row-retention checks and the setup and
publication obligations remain those of the imported proofs. The hit and
prepared-shortcut source lifts remain separate obligations for histories
that take those arms. The compiler, Solidity execution rules, and the
authentication of this projection remain trusted.

## Focused replay

Use the pinned SolidCore build, native Lean 4.36.0, native solc 0.8.35 and
Chromium described in the [NativePrepare replay](../NativePrepare/README.md#focused-replay).

```sh
python3 formal/solidcore/inv16/TailExecution/replay.py \
  --lean "$(command -v lean)" \
  --solc "$(command -v solc)" \
  --solidcore "$core"
```

The runner checks the dependency and Solidity sources against the requested
revision, reuses the native/setup source binding, checks the setter layout
and the emitted IR flow from the zero guard to the packed root store, and
rebuilds the proof imports and concrete guard in scratch. The runner
requires the exact axiom set for each reported new theorem.
