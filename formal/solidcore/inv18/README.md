# INV-18 Longest fundable prefix

For a fresh engine view on a represented auction book, the clearing length is
the greatest length `j` within total demand and the raise limit such that
`j × max(F, pⱼ) ≤ I`. Here `I` is the REP inventory, `F` is
the closing floor, and `pⱼ` is the minimum on ordinal `j` in
ascending bid-minimum and submission-ID order. A positive fill can end
partway through a bid. Raising only the floor cannot increase the fill.
[Catalogue entry](../../../docs/reference/invariants.html#inv-18)

- [PublicView](PublicView/README.md) connects both clauses to modeled
  `previewFinalization`, including the full clearing result, zero exits,
  checked arithmetic and finalized readback.
- [RepresentedClearing](Clearing/RepresentedClearing.lean) connects the
  catalogue clauses to a represented root. [StorageRows](Book/StorageRows/README.md)
  gets the inorder rows and their exact demand from the snapshot.
- [LotAt](LotAt/README.md) proves the in-range lookup.
  [OrdinalPrices](OrdinalPrices/README.md) proves monotone ordinal prices
  and connects the lookup to the marginal minimum.
- [GreatestPrefix](Prefix/GreatestPrefix.lean) proves maximality over all
  feasible lengths. [FundedFloorOrder](Prefix/FundedFloorOrder.lean) proves
  floor monotonicity on the same book, inventory and cap.

[RefundRead](Refund/RefundRead.lean) supplies the closing funded-lot count to the INV-54 refund theorem. It derives a 138-test budget from the represented tree height, skips the search at cap zero, and establishes the refunded bid’s zero fill using the opening and closing snapshots’ computed ranks.

The eligible-book proof uses a single modeled execution from genesis to the
fresh preview. Each successful early refund adds its bid ID to the refund log,
and later admissions preserve that log. The refund steps and closing preview
share the same opening terms. Eligibility removes exactly the logged IDs,
including every refund recorded before the preview. A positive refund quote on
its own does not remove a bid. Refunded bids start at or beyond the closing fill,
so removing them preserves the filled prefix. The combined public theorem
proves greatest eligible prefixes at both floors and shows that raising the
floor cannot increase the fill. The abstract fixture records two refunds. Filtering only one of their IDs yields
a different book, while a bid with a positive quote and no recorded refund stays
eligible. Modeled submission omits the Solidity admission guard. In particular,
the five lots ahead of the second submission exceed its three-lot capacity.
[Eligible proof](Eligible/Eligible.lean)

## Replay

From the checkout root, use Python 3 (verified with 3.11.2),
Lean **4.36.0** (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`), and
native **solc 0.8.35+commit.47b9dedd**. Set `LEAN` and `SOLC` if they
are outside PATH.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 formal/solidcore/inv18/check.py
```

The [source pins](sources.sha256) bind the current engine, its complete
Solidity import closure and the catalogue at the audited snapshot
`c11e5e56f5dfa5499cbebcab6130d6d550693f99`. The checker compiles that closure
with filesystem imports disabled. It checks the typed declarations and the
compiler-emitted mapping keys, slots and packed fields used by the models,
including the scalar and clearing reads.

The Lean build uses a fresh directory inside this package, removing it on
exit. It compiles the necessary [INV-51](../inv51/README.md) and
[INV-54](../inv54/README.md) sources from the same checkout, followed by every
INV-18 module with warnings treated as errors. It audits the proof roots for
Lean's standard axioms only. No prior proof run, proof objects, or external
build directory is required.

## Snapshot and execution assumptions

The same storage words and mapping-address function serve both previews.
The mapping function is supplied as a premise for the Solidity padded key
and slot. INV-54 admission history starts at genesis and supplies a decoded
reachable INV-51 tree with positive bid amounts and minima. The packed
snapshot must represent that tree, including its root, child links and exact
raw lot caches. The zero cursor has zero cached lots.

The fresh branch assumes the decoded finalized bit is clear, the auction
is initialized, the cap is at most the target, and the compared floors
are aligned to the same nonzero grid. Inputs and scalar reads are uint256
words. The cash product must fit in uint256 at the full target, as implied
by the stronger uint128 check at auction setup when the stored scalars
match the setup. Fuel exceeds root height to include the final zero-cursor
test. The finalized branch returns the stored struct independently of cap
and floor.

The source-level execution model uses the checked Solidity reads, branches
and arithmetic. Its link to the Solidity body is a manual source audit
backed by the pins, compiler checks and focused fixtures. Concrete
establishment of the storage representation and correspondence between the
modeled refund history and a concrete transaction trace are outside the claim,
as are compiler and EVM semantics, gas, ABI encoding, finalized clearing
provenance and settlement effects.

## Focused auction fixtures

With the checkout's pinned Bun dependencies and Anvil on PATH, run the
engine fixture that compares fresh previews against an independent
brute-force prefix model across caps and aligned floors. The full-stack
floor fixture exercises the closing grid and engine clearing at different
closing prices. A targeted ETH-only fixture also checks the REP backing
of filled lots under a higher closing floor.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts solidity/ts/tests/auditAuctionEngineFuzz.test.ts --test-name-pattern 'exhaustive small configurations'
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts solidity/ts/tests/auditAuctionSecurityPoolFloorFuzz.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts solidity/ts/tests/statoblast/securityPoolEthOnlyAuction.test.ts --test-name-pattern 'a higher closing floor'
```
