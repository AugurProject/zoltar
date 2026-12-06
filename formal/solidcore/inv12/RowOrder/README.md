# INV-12 allocation through the last source choice on each row

For each committed source export, `Ordered` examines only earlier exports to
the same physical child key. If all of those earlier exports belong to the
source, `assigned_bound` proves that assigned cash fits within frozen cash.
When all frozen commitment has chosen and at least one branch is nonempty,
the difference is at most the distinct child-key count minus one, and hence at
most the distinct source-outcome count minus one. Foreign choices may write a
row after its last source choice, including while source choices on other rows
are still pending.

The proof constructs a second committed execution containing the source
exports in their original order. It retains freezes and proves that the
source's owner-recording and snapshot reads agree at each choice. Equality
of the getter at the two cuts then gives equality of the source credits.
Foreign choices and rolled-back subtrees preserve the comparison.
`BranchCount.assigned_bound` supplies the floor-sum result on the second
execution.

`dominance_funding_bound` permits earlier foreign contributions as well.
At each source choice let `u` be the weight of the previous source exports
to this key and `v` the extra weight on the physical row. With
`G(w) = floor(frozenCash * w / frozenCommitment)`, the sufficient condition is
that the previous row cash is at most `G(u) + G(v)`. The source's next
credit is then at least its credit in the source-only execution.
`WeightDominance` checks this condition for every reachable prestate with
the specified export prefix and source snapshot. It compares field values
before the write and permits positive extra weight. `orderedDominance`
derives the condition from row order by taking the extra weight to be zero.
At first funding the source's checked subtraction supplies the separate
upper bound on assigned cash. The theorem gives the actual stored amount and
both branch-count bounds.

The successful choice guard orders the previous and updated physical cash.
It supplies no comparison with the source-only floor increment. The general
result therefore retains a row-order or cash-dominance premise. The proof
models committed source-field writes and the rollback of an enclosing frame.

Run the Solidity writer census, operand checks, and Lean 4.36.0 proof from the
repository root with solc 0.8.35.

```sh
python3 formal/solidcore/inv12/RowOrder/replay.py --lean /path/to/lean --solc /path/to/solc
```
