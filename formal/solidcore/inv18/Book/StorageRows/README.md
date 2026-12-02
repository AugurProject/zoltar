# INV-18 storage rows

`StorageRows.lean` derives one inorder table from the physical links in an
INV54.BidPrefix snapshot. Each row uses the same fuel budget and reads the bid
amount, minimum, and subtree lot cache from the same memory. A traversal from
any represented cursor returns the model's inorder IDs at every budget at least
as large as that subtree's height. The zero cursor terminates traversal and
`Represents` supplies its zero cache.

`represented_rows` takes INV51 reachability, the production-root representation,
and positive entries. `admission_facts` derives reachability and entry
positivity from INV54's admission history starting at genesis. The two guards
come from different models: INV51 supplies positive amounts and INV54 supplies
positive minima.

`represented_funded_greatest` uses `row_facts` for validity and total demand,
`OrdinalPrices.selectedMinimum_spec` for the ordinal price hypotheses, and
`funded_eq` for the result on the stored root. The theorem assumes the packed
snapshot represents that root. Its conclusion concerns the INV54
natural-number funded model and the canonical ordinal minima of that book.

See the [source-only INV-18 replay](../../README.md#replay) to verify this proof.
