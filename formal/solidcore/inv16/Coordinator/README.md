# INV-16 Coordinator edge selection

The Solidity 0.8.35 AST checker resolves the declarations used by the
coordinator at baseline `348eed4c77`. It checks that:

- `child` comes from `zoltar.getChildUniverseId(parent, outcome)` and the storage
  alias used in the final assignment points to `branches[child]`.
- The reached tail reads `branches[parent].fixedRoot` and takes the
  `forkQuestionId` field from the public `zoltar.universes(parent)` result.
- The guard and setter both use that root and question on the same
  `SecurityPoolQuestionMap.Store`. The zero arm replaces the local root with
  the setter result, using checked `outcome + 1`. The final assignment copies
  the selected root to the child.
- The public view reads the requested universe's root with the requested
  question and decodes the resulting word into the Boolean and outcome pair.

The checker verifies the selected Solidity files against the baseline Git
blobs before extracting the literals. Lean checks the literals against the two
cached models, including the zero map sentinel and the ordinal for Invalid.

`Inv16Coordinator.firstFix` and `inheritFix` give the successful action traces
and selected child roots. `selectedEdge` connects the public result at the
parent's fork question to the cached snapshot model. `checkedWriteWord` covers
the full uint256 range, including checked-addition overflow at the maximum
word. `publicInvalidAndAbsent` distinguishes a fixed Invalid from absence even
though both expose outcome zero.

The model starts after the unprepared child's setup reaches the tail. It
takes the resolved child ID, root mapping and parent fork question as inputs.
Map operations use `AlreadyFixed.MapInterface`. On a first fix, successful
`set` and readback at the returned root are explicit premises. Across an
inherited hit, the same store and root are supplied to `get`.
This establishes a correspondence for the selected AST slice and the
conditional model results. The concrete child setup, map implementation, and
proof that Solidity execution supplies the map premises remain external.

For the current audit at main `4e35331bcc` with solc 0.8.39, run the [Catalogue checker](../Catalogue/check.sh) using its [replay instructions](../Catalogue/README.md#replay).

For the historical replay, run `sh formal/solidcore/inv16/Coordinator/check.sh` in a checkout containing this package and the Solidity inputs from `348eed4c77`. The compiler input and the selected files in the worktree must both match that revision. Set
`SOLC` and `LEAN` to the Solidity 0.8.35 and Lean 4.36.0 executables as needed.
The checker reads the cached Lean objects under
`/tmp/fixed-invalid-decode.dglDp74L` and `/tmp/zoltar-no-set.vcOmT9YX` by default.
Override those directories with `INV16_DECODE_CACHE` and `INV16_WRITE_CACHE`.
Set `INV16_COMPILER_PROFILE` to reuse a cached main compiler input source map
in JSON form. Without it, the checker uses the repository's main compiler
profile builder. It compiles the two new Lean modules into unique scratch.
