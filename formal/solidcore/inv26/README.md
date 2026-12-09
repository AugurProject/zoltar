# INV-26 Carry proof geometry

> **Historical only.** Main `4e35331bccf864d51559617cd82986ab517b20bc` has no
> INV-26. Commit `367920db29` (#1908) replaced Merkle-mountain-range carry proofs
> with direct lookups of carried deposits in ancestor games. It deleted
> `MerkleMountainRange.sol`, `EscalationGameProofVerifier.sol` and their
> catalogue entry. This directory remains a record of the proof at
> `dfde6bb065`. `bind_source.py` checks that historical revision, so it fails on
> later checkouts and is not a current-source runner.

The catalogue entry at
`dfde6bb0652cf8c92ea8341fc20ead5fd32b296b` required the mountains to partition
the supported leaf interval without gaps or overlaps. The containing mountain
determines each leaf's offset and branch orientation. The proof has exactly
`peakHeight + popcount(leafCount) − 1` sibling hashes.

## What Lean proves

- `partition` and `unique_mountain` cover exactly the integer interval
  `[0, leafCount)` and identify its unique containing mountain at every
  position. Each mountain starts at the end of the preceding one and spans
  `2^height` leaves. `span_heights` proves that the total span is
  `leafCount % 2^64`, which equals `leafCount` on the supported domain.
  `mem_heights` and `high_bits_clear` identify the counted peaks with the full
  binary popcount for those inputs.
- `verifier_geometry` characterizes all inputs that pass the leaf, peak and
  sibling-length checks. It covers rejection for an out-of-range leaf,
  incorrect height or any other sibling length. Zero leaves have no
  admissible proof.
- `offset_and_orientation` proves that the unique within-peak offset is
  `leafIndex − peakStartIndex` and that the verifier's bit at level `l` is set
  exactly when the node index `offset / 2^l` is odd. `child_index` proves
  that this bit is the child index within its parent.
- `otherPeaks_length` gives one suffix entry per other set bit.
  `accepted_sibling_reads` proves that the two loops together read exactly
  the indices from zero through `siblings.length − 1`, once and in order.
  `accepted_bounds` bounds the peak end by the leaf count, the height by
  63, the peak count by 1 through 64, and the sibling length by 126.

## Source correspondence

The proof is a manual projection to Lean natural numbers. The binding script
checks the catalogue entry and the exact bytes of five Solidity files.
The following correspondences are checked by reading those sources.

| Solidity | Lean projection |
| --- | --- |
| [EscalationGameTypes.sol](../../../solidity/contracts/statoblast/EscalationGameTypes.sol#L13) fixes the peak table width at 64. [EscalationGameDepositDelegate.sol](../../../solidity/contracts/statoblast/EscalationGameDepositDelegate.sol#L72) requires an installed snapshot count below `2^64`. | `width` and `Supported` |
| [EscalationGameProofVerifier.sol](../../../solidity/contracts/statoblast/EscalationGameProofVerifier.sol#L146) scans set bits from height 63 to 0, adds `1 << height` to the running end, and returns at the first end above the leaf index. | `heights`, `mountains` and `locate` |
| [EscalationGameProofVerifier.sol](../../../solidity/contracts/statoblast/EscalationGameProofVerifier.sol#L173) counts set bits from height 0 to 63. | `peakCount`. Reversing the traversal preserves its length. |
| [EscalationGameProofVerifier.sol](../../../solidity/contracts/statoblast/EscalationGameProofVerifier.sol#L182) checks the global index, supplied peak height and sibling length. The local loop reads `siblings[level]` and puts the current node on the left when its offset bit is zero, or on the right when it is one. | `shape`, `currentIsRight` and the prefix of `siblingReads` |
| The verifier's second loop scans heights from 0 to 63, inserts the computed peak root at the selected height and reads one suffix entry at every other set height. [MerkleMountainRange.sol](../../../solidity/contracts/statoblast/MerkleMountainRange.sol#L16) then bags the resulting ascending-height array. | `otherPeaks` and the suffix of `siblingReads` |
| [EscalationGameCarry.sol](../../../solidity/contracts/statoblast/EscalationGameCarry.sol#L163) passes the recorded snapshot count, the supplied global leaf index and the field named `merkleMountainRangePeakIndex`. This last field is checked as a height. The caller separately compares the computed root with the snapshot root. | Geometry ends at the verifier's shape and sibling traversal. |

The supported interval includes the empty snapshot and ends at `2^64 − 1`.
The append loop [caps the destination height](../../../solidity/contracts/statoblast/EscalationGameDepositDelegate.sol#L270).
Starting at a supported count, a successful append adds one, and an append
at `2^64 − 1` would encounter 64 consecutive set bits and fail the height
guard. The standalone verifier has a `uint256` count argument. The claim is
restricted to the carry domain even if other counts are supplied directly.

The source interpretation assumes standard Solidity semantics for unsigned
shifts, masks, comparisons and checked arithmetic, and a call to the
recorded verifier implementation. On that domain the running ends are at
most `2^64 − 1`, the offset subtraction cannot underflow after selection,
and after the height check the sibling-length calculation has positive
peak count and small operands. The fixed loop bounds and exact read
schedule make the geometry independent of hash values. The package does
not establish compiler or EVM equivalence, snapshot reachability,
canonical wiring, gas or ABI handling, or authenticity of the computed
root. It uses no cryptographic assumption.

## Validation

The payout change in #1882 preserves the peak search, proof traversal and append height guard. The updated source pins, catalogue entry and Lean proof were replayed on the merged sources.

From the repository root with cached Lean 4.36.0 and the repository's Bun
and Anvil dependencies:

```sh
python3 -B formal/solidcore/inv26/bind_source.py
lean formal/solidcore/inv26/Inv26.lean
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'MMR peak geometry' \
  solidity/ts/tests/escalationGame/reportingArithmetic.test.ts
```

Lean checks boundary examples and prints axiom dependencies for the main
results. The catalogue fixture exercises the deployed verifier with small
and extreme counts. Its identical dummy hashes test shape acceptance and
wrong-height rejection. The orientation result comes from the Lean
arithmetic and the source mapping of the hash arguments.
