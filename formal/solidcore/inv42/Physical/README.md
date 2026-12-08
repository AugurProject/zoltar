# INV-42 physical append and root readback

Baseline `0074213168`. This proof covers the maturity map's successful library calls on one storage instance. A canonical public root is a zero-extended uint48 node ID in a uint64 word.

| Clause | Proof |
| --- | --- |
| Append-only writes and readback | `public_appends` derives the checked allocations from INV-42's successful decoded helper returns. `public_replay` constructs their word-level replay. `Writes.readback` recovers the counter and every represented row through the final frontier. `Writes.oldCells` preserves every path, units and correction word through the initial frontier, including row zero. `Writes.outside` frames all addresses outside the counter and fresh rows. `Writes.counterPadding` preserves the counter word's high 208 bits. `Writes.noAllocation` gives exact memory identity when the frontier stays put. |
| Positive timestamps and independent modular sums | `positive_update` gives the point and inclusive-prefix laws at the returned root. `positive_residues` gives the two separate modulo 2²⁵⁶ formulas in terms of the before and after stored point readbacks. |
| Reordering and additive inverse | `permutation` compares the point, inclusive-prefix and units-total reads from the two actual word images in the replay. `inverse` compares the corresponding reads before and after applying the two independently negated residues. `physical_example` gives two successful `WordRuns` histories from zeroed storage at base zero, where the counter and all row lanes for IDs 0 through 3 are distinct. Their returned uint64 words are 2 and 1, and their physical point, inclusive-prefix and total reads agree. |
| Historical roots | `retained` preserves the row and all three reads of any root already modeled at the start of a successful suffix. To retain an intermediate root, start the suffix at the snapshot that produced it. |
| Timestamp zero | `zero_sentinel` gives exact identity of the complete storage image and of the full uint64 input root for every delta. The identical inputs preserve all three readbacks, including when a caller keeps a noncanonical root word. |

## Storage and correspondence premises

The storage image is a function from uint256 word addresses to uint256 words for the account containing `Store storage self`. Its base is supplied by the caller. The replay checks solc's relative layout, with `lastId` occupying the low 48 bits at the base, the mapping at base plus one, and three full words starting at each row's mapping address. It reuses INV-16's published Keccak mapping slot and INV-51's packed-field write and padding proof. Mapping keys and slots use the Solidity 32-byte encoding, with word offsets added modulo 2²⁵⁶.

`Separated base old limit` is a hypothesis on those actual word addresses. Every row lane through `limit` is apart from the counter word. Each fresh ID in `(old, limit]` has distinct lanes, and those lanes are apart from all lanes of earlier IDs, including zero and rows allocated earlier in the same trace. No separation between two old rows, between unallocated rows beyond the limit, or between independent map instances is required for these local theorems.

To apply this result to a Solidity execution, supply the initial storage representation, a depth-25 INV-42 model at the canonical root, and zero cached amounts at row zero. The normal-return correspondence must identify the executed `add` with `PublicReturn`, or, for a sequence, match its successive `runPublic` returns and chronological counter/row effects to `Writes` at the same base. The write model accounts for the complete effects on the selected storage image, so intervening writes to that image must be absent or separately shown to preserve the required correspondence.

The focused bytecode replay checks the correspondence on the two example histories and on guard calls with a noncanonical uint64 root. It compares each returned root, the ordered SSTORE address/value pairs for the counter and all three row lanes, and the persisted words with the Lean fixture.

For query application, the Solidity reads must follow the pinned `get`, `prefix` and `total` semantics on the recovered rows and canonical root, including the uint48 cast, bit fields, and modular arithmetic. `readback_queries` proves that executing the modeled queries on physical words gives the abstract query results with enough traversal fuel. The zero-key identity applies to any query on the identical physical storage and root inputs, regardless of the canonical-root premise used for query refinement. The replay compares all three Solidity queries with the Lean fixture after canonical returns, including cutoffs at and around the populated keys. The general theorems retain the execution correspondence premises, assume successful normal returns, and require separation at the selected base and allocation interval.

## Focused replay

Use Bash, Python 3, GNU sha256sum, native solc 0.8.35+commit.47b9dedd, Lean 4.36.0, and a local Anvil executable. The replay defaults to the repository’s pinned Anvil via `node_modules/.bin/anvil`. Set `ANVIL` to use an explicit executable. Prepare the shared SolidCore checkout as described by [INV-42](../README.md).

```sh
SC=/path/to/built/solidcore \
LEAN=/path/to/lean-4.36.0/bin/lean \
SOLC=/path/to/solc-0.8.35 \
  bash formal/solidcore/inv42/Physical/replay.sh
```

The replay checks the catalog and Solidity source pins and validates the compiler layout probes. It checks the INV-16 encoder, imported INV-42 bodies and INV-51 packing sources against baseline Git objects and verifies the first Keccak and word artifacts resolved on Lean’s search path against pinned SHA-256 digests. It rebuilds the required INV-42, INV-16 and INV-51 modules in a temporary directory.

The focused probe separately recompiles each of three Solidity mutants with a refreshed source digest. Removing the zero-key guard must change the returned uint64 word, corrupting the branch correction write must change the SSTORE trace, and making the cutoff exclusive must change the equal-key prefix read. The driver requires each mutant to compile and fail at the intended comparison.

The axiom audit allows the standard Lean axioms and native reduction trust for the represented update and sequence theorems and the finite Keccak separation check. It rejects missing reports and `sorryAx`. Under Lean 4.36, native reduction trust appears as per-proof certificate axioms (`<owner>._native.<tactic>.ax_<n>`) instead of `Lean.ofReduceBool` and `Lean.trustCompiler`. Each native theorem must use exactly its expected certificate owners: the `bv_decide` lemma `MaturitySplit.extractTwoSlots` from `../deps`, and, for `physical_example`, also the module's own `native_decide` lemma `example_separated`. Every other theorem must have no certificate.
