# INV-01 at be7b56b45c

Replay from the repository root with:

```bash
bash formal/solidcore/inv01/Current/replay.sh
```

The runner uses Lean 4.36.0 and native solc 0.8.35 from PATH. Set
`LEAN`, `SOLC`, or `ANVIL` to override their paths. It uses Python 3's standard
library, Git with the pinned commit available, and an Osaka-capable Anvil
executable. The runner finds Anvil on PATH or in the existing root dependency
tree. Lean output goes into a temporary directory, and the script starts and
stops a local Anvil process for the compiled calls.

## Domain and theorems

Let `W = 2^256 − 1`, `B = 10,000`, and `A = 10^18`. The Solidity domain
consists of uint256 inputs `R, K, M, H, p` with `K, M, p > 0` and `H ≥ B`.
`R` may be zero and `M` may be below `B`. Lean represents inputs as natural
numbers, with `R ≤ W` explicit in the checked theorems and all other ABI bounds
inherited from the Solidity input types. Some arithmetic theorems quantify
over a wider natural-number domain.

- `rounded_iff` eliminates the three ceilings in reverse order. The
  mathematical forward quote is at most `R` iff `p ≤ L`, where
  `L = floor(floor(floor(R B / H) B / M) A / K)`.
- `forward_execution` and `inverse_execution` give the exact result of each
  checked sequence. Health-adjusted backing `floor(R B / H)` fits by
  `adjustment_fits`. `inverse_overflow_iff` covers both inverse stages. The
  first floor can overflow even when the mathematical final quotient fits.
- `sufficient_iff` proves the catalogue equivalence for successful calls.
  `healthy_iff` also proves that every positive price at or below a returned
  boundary has a successful forward quote, with each intermediate fitting.
- `boundary_succeeds` applies that result at the positive boundary itself.
  `successor` proves that when `L < W`, `L + 1` is a valid word and the
  forward quote either reverts or returns strictly more than `R`. If `L = 0`,
  the first admissible price is its successor.
- `maximum_no_successor` proves that a returned `W` has no uint256 successor
  and every positive word price can be quoted with sufficient backing.
  `zero_commitment_sentinel` checks the separate zero-commitment branch
  outside the stated positive-commitment domain.

## Source correspondence and trust

`check.py` compares the compiler source closure byte-for-byte against
`be7b56b45c4ac3814602829fcb3f8d1a612a252a`. It matches the exact helper and
wrapper bodies from the solc AST and checks resolved declaration IDs for the
two floor calls, three ceil calls, constants, and direct call inventory.
The native production callers are the capital ledger, lifecycle and repair
auction delegates, the repair auction, and the production index. The inverse
selector is on `InspectableCommitmentIndex` in `CommitmentIndexHarness.sol`.
The forward selector is on `SecurityPoolCommitmentIndex`, and the capital
ledger delegates its forward view to that selector. The census covers all
top-level Statoblast source units, the inverse harness source, and their
import closure. Three legacy OpenOracle pragmas are widened in memory for the
AST census only. The compiled fixture closure uses original pragmas.

`Model.lean` is an explicit checked arithmetic projection of those bound
bodies. The health adjustment is the catalogue's full-precision floor applied
to the harness input, with `H = B` giving the unadjusted production quote.
The projection uses the pinned OpenZeppelin `Math.mulDiv` contract: full-width
product, floor quotient when representable, ceil obtained by a checked
increment for nonzero remainder, and revert on zero divisor or overflow.
`mulDiv_overflow_guard` proves that the Solidity high-limb comparison is
equivalent to floor quotient overflow for a positive divisor.
`ceiling_overflow` proves the exact overflow condition for the two-step
rounding overload. The successful 512-bit quotient implementation, Solidity
and EVM semantics, and correspondence of the checked source projection are
trusted. The proof covers helper calls on the stated operands. Caller binding
establishes dispatch and does not establish state reachability, operand
construction, surrounding guards, or resource sufficiency in transactions.
Compiled fixtures independently check selected runtime behavior including
the precise overflow panic payload.

## Verified replay

These results were recorded on Lean 4.28.0, before the move to Lean 4.36.0
and SolidCore `64889b3f72f0a773f92d17fcc5f7409c12549626`. They have not been
re-recorded.

- Lean 4.28.0, commit `7e01a1bf5c70fc6167d49c345d3bf80596e9a79b`. All 13
  printed theorem audits passed. The axiom union is `propext`,
  `Classical.choice`, and `Quot.sound`.
- Native solc `0.8.35+commit.47b9dedd.Linux.g++`. Resolved AST binding passed
  across 102 pinned sources with 10 inverse and 4 forward direct callers.
  Lean checks its basis-point denominator and price scale against equalities
  generated from the compiler’s resolved Solidity literals.
- Anvil `1.5.1-v1.5.1`, Osaka. Two deployments from an 11-source native
  compiler closure succeeded. Across 48 adjacent-price domains, 143 compiled
  calls returned the expected values. The boundary controls added 11
  successful returns and 7 exact `Panic(0x11)` reverts. The 161 calls include
  an exactly representable maximum, zero-commitment sentinel, both inverse
  overflow stages, an overflowing forward successor, each of the three
  forward overflow stages, and overflow in the ceiling increment itself.
