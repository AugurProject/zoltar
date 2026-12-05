# INV-18 ordinal prices

`selectedMinimum_spec` supplies both price hypotheses of
`FixedPrefix.funded_greatest` for the book of bid IDs in INV-51 inorder
order. It assumes the entries are pairwise sorted by minimum and bid ID
and that the canonical table agrees with each entry's lot count and
minimum. Each ordinal in a bid's interval (preceding lots, preceding
lots plus own lots] selects that bid's minimum. The selected minimum is
nondecreasing over all positive ordinals up to and including total
demand. A zero-lot entry owns no ordinal.

`represented_table` derives table consistency from the packed snapshot
relation reused by INV-54 BidPrefix. `represented_lotAt_price` proves
that reading the minimum at the ID returned by the modeled `_lotAt`
recovers the same selected price. The readback assumes INV-51
reachability, a fixed represented storage snapshot and mapping base,
a positive uint256 ordinal within the cached root demand, and fuel at
least the represented height.

Applying `funded_greatest` to a search tree also requires its separate
`BidTree.Valid` hypothesis on that tree and book. Concrete transaction
reachability, bytecode, gas, and funding execution are outside this proof.

See the [source-only INV-18 replay](../README.md#replay) to verify this proof.
