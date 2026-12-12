# INV-12 · Counting branches from committed choices

The rounding bound holds when `b` counts distinct chosen outcomes even if
two outcomes of the same source resolve to one child key. The coordinator
rounds once per storage row. Merging several outcome labels into one row
can only reduce the number of rounding remainders. Repeated choices of
one outcome by different owners also contribute to the same row.

[BranchCount.lean](BranchCount.lean) starts with the committed export list
of the [FullChoice writer proof](../FullChoice/README.md). It selects the
source's exports, counts their distinct raw outcomes, applies the coordinator
route, and counts the distinct resulting keys. The resulting key list has
no duplicates and its length is at most the outcome count. Every listed key
has a witness in the export history. Successful child import requires
positive commitment. The deployed accounting induction therefore gives
strictly positive final commitment at every listed row.

With full coverage at the same frozen cash and commitment cut, the
unassigned cash is at most the key count minus one, hence also at most
the outcome count minus one. The first funding arm stores exactly that
remainder. The opening list, branch count, row positivity, and distinctness
are derived from the run. The caller supplies full coverage and a nonempty
outcome count. The pre-existing [partial-choice execution](../PartialChoiceExecution/README.md)
covers the catalogue's second clause.

**Remaining source attribution.** On a history containing choices from
multiple sources, `compatible` checks that every foreign export misses
the selected source's computed keys. This uses only committed exports
and the routing function. A single-source export history satisfies it
for every routing function. In Solidity the route takes the low 248 bits
of the Keccak hash of the ABI-encoded source and raw outcome. Applying
the mixed-source result requires the real route and a complete committed
prefix satisfying the check. The check only needs to hold through the source’s final choice. Later foreign choices may touch any row. They preserve the source’s assigned cash, and the original frozen snapshot persists until funding. The theorem does not establish that every
possible mixed-source prefix passes. The source-to-history argument and
external commit conditions are those of FullChoice.

The replayed mixed-source example freezes 17 raw cash against 10 commitment.
Two owners choose 3 and 5 commitment into one outcome and a third chooses
2 into another. A second source chooses the same outcome number on a
different row. At first recovery the first source has assigned 16 and
stores 1, attaining the bound for two outcomes. This example uses a
synthetic routing function. A separate count check permits a single
source's two outcomes to share a key.

## Replay

From the repository root, run with Lean 4.36.0 and native solc 0.8.35.

```sh
python3 -IB formal/solidcore/inv12/BranchCount/replay.py --lean "$lean" --solc "$solc"
```

The runner compiles the pinned Solidity inputs at `792b1ad096`, compares
the allocation writer census, checks the choice and recovery operands,
and rebuilds all three Lean modules. It checks the exact axiom reports
for the seven general results and the example.
