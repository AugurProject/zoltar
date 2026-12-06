# INV-16 coordinator storage

This package specializes Readback to the production coordinator at
`c11e5e56f5dfa5499cbebcab6130d6d550693f99`. Solc 0.8.35 reports:

| Declaration | Slot | Byte offset |
| --- | ---: | ---: |
| `branches` mapping | 3 | 0 |
| `Branch.fixedRoot` within the mapped record | 5 | 23 |
| `fixedTree` question-map store | 6 | 0 |

For a `uint248` universe key, the root word is
`keccak256(pad32(universe) ++ pad32(3)) + 5`, with 256-bit slot arithmetic.
The root occupies bits 184 through 247. The Lean model proves extraction,
masked replacement, and preservation of bytes 0–22 and byte 31. The
storage update reads back the new root at the selected child and preserves
every distinct word. The frame for another branch explicitly requires
distinct computed root slots.

## Current source binding

The binder checks the typed getter and reached `_prepare` tail against
the current source pin. The public coordinator getter uses the caller's
universe and question. The `SecurityPool` wrapper forwards both arguments
and the return tuple through its configured `forkController`. The
prepare tail loads the parent root from `branches[parent]`, takes
`forkQuestionId` from the typed `zoltar.universes(parent)` projection,
and assigns through the `Branch storage` alias of `branches[child]`.
The child key is the low 248 bits of the Keccak hash of the ABI-encoded
parent and raw outcome, as in the resolved `UniverseIds.child` helper.

The checker uses the repository's main compiler source map, including the
vendored pragma rewrite and import aliases. It compares the compiled
`fixedTree` member layout with the layout used by the checked library
getters. The current edge literals are checked in Lean against those
imported by Composition. That agreement concerns the selected source
slice. The historical selector's whole-file pin remains at its own
revision.

## Proof boundaries

`firstProposalPublic` specializes the lineage/composition theorem to the
concrete slot-6 getter and the root extracted from the caller's branch
word. Connecting that decoded root to the lineage tip remains a premise.
`inheritedPublic` and `firstFix` model the reached tail and read the
selected question through the physical getter after the packed child
assignment. The caller supplies the actual coordinator account snapshot
at the reached tail, the Zoltar getter's projected fork question, and the
relevant `StorageRep` witnesses. In particular, establishing the
post-assignment representation requires a frame for the question-map
storage or equivalent evidence. The word frame can be applied where
the relevant addresses are distinct.

The first-fix theorem assumes the modeled successful `SetNonzero`
update and the successful physical setter call with its resulting store
and root. The proofs cover the final root-field replacement and source-level
readback. Earlier prepare effects, EVM execution and gas, deployed account
identity and wrapper dispatch, and setter implementation remain external.

## Focused check

Run `sh formal/solidcore/inv16/CoordinatorStorage/check.sh` from the
checkout with `LEAN` pointing to Lean 4.36.0 and `SOLC` pointing to solc
0.8.35. Set `INV16_READBACK_IMPORTS` to the colon-separated import
directories for the checked `Inv16Composition`,
`SolidCore.Solidity.Keccak`, and their transitive imports. The checker
rebuilds the layouts, Getter, Readback, and CoordinatorStorage in a
temporary directory and prints axiom reports. Optionally supply the main
compiler source map as `INV16_COMPILER_PROFILE`. By default the checker
uses the installed repository dependencies to generate it.
