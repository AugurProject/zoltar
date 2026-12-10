# INV-48 current report funding

At main `4e35331bcc`, both successful shared-feed
requests pass the supplied collateral `a` and `ceil(a * p / 10^18)` to the
private `_createReportEscrow` helper, where `p` is the proposed REP price.
The helper uses that REP amount as the third argument of
`rep.transferFrom(sponsor, address(escrow), repAmount)`. The formula applies
at the minimum and with any headroom that satisfies the request's guards.

## Catalogue price domain

The catalogue’s condition `P > 0` includes the raw price 1. For any positive
configured uncertainty, `one_raw_price_excluded` proves that this price
cannot produce a successful quote. The existing two-asset frontier fixture
checks the corresponding rejection. The minimum formula and monotonicity
theorems apply on the successful quote domain. [Issue #1869](https://github.com/AugurProject/zoltar/issues/1869)

## Source correspondence

[bind_source.py](bind_source.py) verifies the SHA-256 manifest for the production
factory's 91-file Solidity import closure and uses solc 0.8.39 to check the feed ABI,
resolved call targets, private visibility, quote assignments and call
operands. It generates Lean constants from the Solidity precision literals.
The compiler input applies the repository main pass's OpenOracle pragma
substitution and import aliases. The upstream oracle's separately built
runtime is outside the proof.

| Source path | Projection in [Funding.lean](Funding.lean) |
| --- | --- |
| `SecurityPoolFactory._getOrCreateSharedPriceFeed` through `SecurityPoolBoundClones.create2` | The factory selects the universe's canonical nonzero REP and writes it into clone-binding word 2. The feed's `reputationToken()` reads that word. |
| `requestSecurityPoolPrice` and `requestSecurityPoolPriceWithOperations` | Both call `_requestPrice` with the original price, supplied collateral and bounty. The callback gas differs by route. |
| `_requestPrice` and `_quoteReportFunding` | The minimum is a guard. The quote stores the supplied amount and its ceiling conversion. The request passes both returned fields directly to the helper with `msg.sender` as sponsor. |
| `_createReportEscrow` | The helper reads the bound REP address, creates the escrow, pulls collateral and calls REP with the original REP parameter. These are projected call events, including the private helper entry. |

The full source hashes pin control flow as well as data flow. The correspondence
between Solidity and the normal-completion projection is reviewed at source
level. Lean checks the projected relation and arithmetic. There is no compiler
correctness or bytecode refinement claim.

The deployment premise is that the factory's immutable implementation is the canonical `SharedPoolPriceFeed` compiled from these pinned sources. The factory constructor checks code presence and the OpenOracle address, which alone do not prove implementation identity. The clone-binding check establishes the REP argument and its readback under that premise.

## Domain and boundaries

- The price getter requires a nonzero uint256 price and a nonzero liquidation
  floor. For percentage precision `D = 10^7` and uncertainty `u < D`,
  the latter is `p * D >= D + u`. In particular, price 1 passes this price
  condition only at zero uncertainty, and any uint256 price at least 2 passes
  it for valid uncertainty. The production configuration requires the sum of
  the two fees to be strictly below uncertainty, so its successful quotes
  have price at least 2. External reads and checked minimum arithmetic must
  also succeed. The rounded products use full-precision `Math.mulDiv`
  with representable results.
- The funding quote additionally checks supplied collateral against the
  price-specific minimum and enforces uint128 collateral, REP and halt bounds
  and a uint96 bounty bound. Fee and halt arithmetic must complete. The REP
  width bound implies `a * p <= uint128.max * 10^18`, so for positive supplied
  collateral the funding path can impose a tighter price bound than the
  price getter. `successfulPriceDomain` records the price gate and uint256
  input domain. `successfulFundingProductBound` proves the product cap. The
  funding projection carries the collateral and REP
  width checks and abstracts the other quote obligations.
- `successfulFunding` composes the projected quote and helper and uses
  `Inv48.sufficient` and `Inv48.initialRep` to show the transfer amount also
  covers the REP minimum. `successfulMinimumMonotone` reuses
  `Inv48.monotonePrice` for fixed collateral and REP minima across successful
  quotes. Collateral and REP minima are treated as the values read by the
  current quote. The proof uses the published arithmetic modules only.
- Success means normal return of the entire public request, including the
  reporting-window and bounty checks, applicable batch validation,
  escrow deployment, collateral pull, REP call returning true, escrow start,
  candidate and applicable operation storage, and any excess-bounty refund.
  The proof does not establish that these obligations can always be met.
- The theorem concerns the call operands for this invocation. The canonical
  `ReputationToken` inherits `ERC20.transferFrom`, which spends allowance,
  moves the specified value and emits `Transfer` on success. That source
  behavior explains the receipt assertions in the tests. The Lean relation
  assumes successful token semantics at the call boundary. It does not model
  arbitrary replacement tokens, transaction-wide balance deltas, later
  oracle custody or settlement, or other invocations.

## Replay

From the repository root, use Python 3, Lean 4.36.0 and native solc 0.8.39.
The replay uses a temporary directory, builds the two arithmetic imports from
source, and checks the exported theorem axiom dependencies.

```bash
bash formal/solidcore/inv48/CurrentFunding/replay.sh
```

The command uses `lean` and `solc` on `PATH`. Set `LEAN` or `SOLC_039` to an absolute executable path to override either default.

With the repository dependencies installed, run the focused deployed-contract
tests. Each route uses supplied collateral strictly above the minimum with
a nonzero product remainder and checks the sponsor-to-escrow REP transfer
in a successful receipt.

```bash
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  ./solidity/ts/tests/statoblast/securityPoolReportFundingRounding.test.ts
```

The generated-model INV-48 endpoint replay remains pinned to its historical evidence revision. Passing this current source-projection replay does not certify those generated endpoints against main, or remove the raw-price-1 counterexample above.
