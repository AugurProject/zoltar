# INV-16 checked first-fix execution

Baseline main `4e35331bcc`. Import `Inv16FirstFixExecution` for the reached
nonzero setter path in `SecurityPoolForkCoordinator._prepare`.

- `run_refines` derives the SetterTrace execution from local checks at
  the question-index, descent, leaf, splice and reverse-pop sites. The
  index prefix checks the physical uint64 index and, on a fresh index,
  the packed counter and distinct index slot. Reuse emits no index
  stores. Allocations read the counter from the preceding writes and
  check the uint64 successor. Packed row writes use the current storage
  word. Equality of the preserved bit ranges justifies the canonical
  entry-snapshot packing. The splice rereads the stopped key after
  the leaf store. Pops check the reread parent and use the selected
  sibling in source order.
- `control` derives the reached getter, setter and selected child-root
  assignment. The question is the second field of the parent universe
  reply. The setter starts at the parent's packed root, receives the
  checked outcome successor, and supplies the uint64 root written to
  the child computed from the parent and raw outcome.
- `correspondence` derives SetterStorage's last-word effects and the
  post-assignment map and counter representations. It extends an
  initialized lineage at the original question and gives the first
  proposal readback for every question at the child. A separated
  retained branch keeps its pointer and lookup, including a lookup
  of the question that has just acquired a global index.

The input snapshot is taken after the earlier child setup in
`_prepare`. The theorem takes its decoded map representation, raw
rows and counter readings, plus the lineage ending at the concrete
parent root. The physical getter guard establishes the modeled miss
using that lineage. The execution checker tests operands as it
proceeds and returns the resulting storage and root. The theorem
does not take a final write summary or a child-root equality as an
input.

The applicable address premises are `SetterTrace.Separate` for the
map, `AssignmentSeparate` for the child root field, and
`BranchSeparate` for each retained branch under observation. Map
separation justifies grouping the links fields into one word store
after the counter, key and value stores. The join also checks that
the counter store leaves the right representative key unchanged.
The premises compare concrete wrapping word addresses and do not
require global Keccak injectivity.

This is a soundness theorem for successful checked source-level
execution. The local operand checks use the source's unsigned word
interpretation, shift direction and `Math.log2` convention. The replay
binds the reviewed source bodies and compiler layout. It does not prove
that all successful EVM calls pass the local checks. Account and
dispatch provenance, earlier child setup, gas, revert and rollback,
bytecode refinement and zero-value deletion are outside this module.

## Focused replay

Use Lean 4.36.0 and native solc 0.8.39. Point the shared import paths
at the checked SolidCore and EvmYul Lean build directories.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc \
INV16_SHARED_IMPORTS=/path/to/solidcore/lib/lean:/path/to/evmyul/lib/lean \
sh formal/solidcore/inv16/FirstFixExecution/check.sh
```

The check binds the setter and Math source hashes, reruns the current
coordinator source and layout selection, replays the Lean dependency
chain, audits the theorem dependencies, and evaluates the examples.
Each run rebuilds Catalogue and its repository imports from source in the temporary directory.
Examples exercise fresh and reused indices across sibling branches, packed
neighbor preservation, an optional splice, a reverse pop, retained reads,
a repeated-question guard hit, and index exhaustion.
