# INV-40 threshold steps

[Catalogue entry](../../../../docs/reference/invariants.html#inv-40) · [Lean proof](Inv40Current.lean)

For a successful supply read `S` and constructor-valid divisor `D`, `getters` proves that the fork threshold getter and the non-decision threshold computed from it return successfully. `ceilings` characterizes the two returns by `S ≤ k*D` and `S ≤ k*(2*D)` for every candidate bound `k`. For each divisor `d ∈ {D, 2D}` and positive `S`, `catalogue` proves that `δ = 1 + ((S−1) mod d)` is at most `S`, that the threshold drops by exactly one at `δ`, and that every smaller reduction preserves it. This includes `δ−1` and a reduction all the way to zero. The effective divisor `2D` is a mathematical natural. The non-decision threshold divides the fork threshold by two and adds its remainder.

## Source correspondence

The source check pins the Solidity import closures of [Zoltar.sol](../../../../solidity/contracts/Zoltar.sol) and [SecurityPoolUtils.sol](../../../../solidity/contracts/statoblast/SecurityPoolUtils.sol), 19 files, to the current source baseline. It compiles those bytes with solc 0.8.39 and checks the public view signatures and selectors, their AST call edges, the private helper edge, the immutable inputs, the storage fields used by the projection, and the exact body `t / 2 + (t % 2)` of `SecurityPoolUtils.nonDecisionThresholdAttoRep`.

| Solidity path | Lean projection |
| --- | --- |
| `getUniverseTheoreticalSupplyAttoRep(0)` with zero genesis fork time | `freshGenesisRead` uses the successful external theoretical supply, checks the protocol cap and the burned counter, then performs checked subtraction. |
| Same getter with nonzero genesis fork time | `frozenGenesisRead` reads the frozen word at the current snapshot. |
| Same getter with a nonzero universe ID | `childRead` gives zero for the zero token address. For a registered child, the successful `ReputationToken.getTotalTheoreticalSupply()` observation is the child's current `totalTheoreticalSupplyAttoRep` storage word. |
| `getForkThresholdAttoRep` → `_forkThresholdAttoRep` | `privateHelper` proves that the positive divisor makes division and remainder succeed and that the quotient plus remainder indicator fits a uint256. |
| `SecurityPoolUtils.nonDecisionThresholdAttoRep(zoltar.getForkThresholdAttoRep(id))`, as computed by [QuestionLedger](../../../../solidity/contracts/statoblast/QuestionLedger.sol#L333) and [SecurityPoolFactory](../../../../solidity/contracts/statoblast/factories/SecurityPoolFactory.sol#L164) | `nonDecisionOfFork` composes the fork result with `nonDecisionThresholdAttoRep`. `getters` shows that the division and remainder by two succeed and their sum fits a uint256, and reuses the ceiling identity. |

The current replay checks source identity and compiler metadata, and Lean proves the
logical storage and word-operation projection. The generated refinement below now
checks the actual public getter, private fork helper and non-decision library body.
The supply read's storage and external-call observations remain explicit premises;
its logical branches are the source correspondence described in the table.

Assumptions are an ABI-valid uint248 universe ID, uint256 words for the selected reads, correct logical storage observations, and an initialized immutable divisor `D > 1` as required by the constructor. A live external read must return a uint256 word. For fresh genesis that word must be at most `Constants.MAX_ATTO_REP` and at least the burned counter. For a registered child, the read assumes the selected token is the canonical `ReputationToken` with its theoretical-supply getter. Frozen genesis and the missing-child branch require no external response. The step theorem compares successful snapshots for the same ID and divisor, with returned supplies `S−loss`; each snapshot may select a different read branch. The proof claims the comparison of thresholds conditional on those observations. Reachability of specific burns or snapshots, transition ordering, token deployment and authenticity, storage encoding and ABI decoding at runtime, gas, and exact revert data are outside the projection.

## Replay

With Lean 4.36.0 and native solc 0.8.39 on PATH, run from the repository root:

```bash
bash formal/solidcore/inv40/Current/replay.sh
```

Set `LEAN` and `SOLC_039` to executable paths if needed.

Replay compiles the existing pure `Inv40Thresholds.lean` arithmetic and the current proof in a temporary directory. It treats Lean warnings as errors and checks the exported proof dependencies against `propext`, `Classical.choice`, and `Quot.sound`.

The focused compiled fixtures are in [zoltar.test.ts](../../../../solidity/ts/tests/zoltar.test.ts):

```bash
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'exact supply steps|rounds every nonzero|genesis tracks external|genesis fork thresholds|invalid fork threshold divisor' \
  ./solidity/ts/tests/zoltar.test.ts
```

## Generated helper refinement

`Inv40MainProved.forkGetter` executes the generated `getForkThresholdAttoRep` body,
including its supply read, nested scope, saved supply temporary and private helper
call. Its read observation includes the complete interaction transcript and the
post-call runtime; the proof preserves both. `nonDecisionHelper` executes
`SecurityPoolUtils.nonDecisionThresholdAttoRep` on the fork result and proves
`ceil(S / (2*D))`, using a mathematical `2*D` rather than a word multiplication.
Both helpers' complete bodies, parameter and return bindings, and the public
getter body are checked against the generated models.

The existing `fork_le`, `nonDecision_eq` and `bothSteps` proofs supply the two
ceiling characterizations and the exact least reductions. The recursive axiom
audit keeps the original standard-axiom and native-evaluator rules. The four
frozen-genesis fixtures retain supplies 11, 10, 1 and 0 at divisor 5. They execute
the actual public fork call and the current library body with a fail-closed empty
responder; they do not call the removed non-decision getter. The historical
bindings for the former getter bodies remain separate from this entrypoint.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-thresholds
```

The checked model directory must include both `Zoltar` and `SecurityPoolUtils`.
The current producer assigns the utility model a stable `Inv40UtilsGenerated`
namespace, independent of inventory order. The current-source replay above
continues to check the supply projections and both threshold-step clauses.
