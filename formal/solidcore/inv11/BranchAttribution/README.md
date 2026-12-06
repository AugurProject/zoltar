# INV-11 branch attribution

For a frozen source with cash `C` and positive commitment `K`, a choice
writes `floor(C × k / K)` to the child selected by its actual source and
outcome. Here `k` is the child's cumulative chosen commitment **after** the
addition. The coordinator emits the raw source, owner, outcome and exported
commitment together after successful import.

[BranchAttribution.lean](BranchAttribution.lean) proves what subsequent
reads return for every finite committed [CashAllocation execution](../CashAllocation/README.md):

- At a physical child key, the chosen word is the sum of all positive
  commitments routed there. If there are any, the gross word applies the
  last such choice's frozen source cash and denominator to that whole
  sum. Earlier writes may come from any source. A freeze, an unrelated
  write or a reverted outer call preserves the last committed allocation.
  An empty key reads zero. The same gross word supplies the pre-adjustment
  branch-start operand.
- For a fixed source, grouping the exports into subtotals and reordering
  them preserves the amount for each physical branch. More generally, two
  successful orders with the same routed exports have the same gross word
  whenever their last writer uses the same source with the same frozen
  inputs. The result uses one division after summing commitments.
- To attribute an exact raw `(source, outcome)` to a physical row,
  `chosenIdentifies` proves a necessary and sufficient condition. Sum the
  committed export weights carrying that exact pair. The sum equals the
  row's chosen word **if and only if** every committed export routed to
  the key carried that pair. The strict positivity checked by child import
  is essential to the reverse implication. This condition is observable
  using the canonical receipts and chosen word alone. Once it holds,
  `grossFromChosen` gives the gross cash equation independently. A rounded
  cash value alone can coincide across different commitment totals.

The production `_prepare` computes the key on both paths. Its prepared
shortcut returns that key before the initialization writes to `branch.parent`
and `branch.outcome`. The current request therefore identifies its own
contribution and the frozen inputs used for its write. It supplies no
check on the raw request labels of earlier contributions already in the
row. Exact raw-outcome attribution over an entire history uses the finite
condition above. No property of keys for unexecuted requests enters these
theorems.

## Scope and replay

The proof starts with fresh coordinator storage and covers complete
committed projected traces. Freeze values and settled owner commitments
come from their production read points. Comparing orders assumes the same
owner commitments at those reads and successful completion of each order.
Applying the result to chain data requires a complete ordered history for
the canonical coordinator and alignment of its getter and freeze reads
with that history. The kernel proof uses the existing checked-source
projection of the coordinator's allocation writes and floor division.

From the repository root, using native solc 0.8.35 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv11/BranchAttribution/replay.py \
  --solc /path/to/solc-0.8.35 --lean /path/to/lean-4.36.0/bin/lean
```

Replay compiles the Solidity sources at
`de6c1cb656cc47170132344b0bd4736ee5db6f91`, checks the allocation writer
census, branch selection, child import, public event ABI and sole emitter,
and rebuilds the imported and local proofs in scratch. It compares all
eight exact axiom reports.
