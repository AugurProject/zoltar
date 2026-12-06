# INV-31 ordinary failures and direct recovery

For ordinary protocol errors, the ledger returns at most **164 bytes** to the feed. A successful canonical operation returns zero bytes. This discharges the 512-byte return-data premise in [BatchWindow](../BatchWindow/README.md) for all these outcomes, including an exhausted child allowance. A failed operation can consume its full allowance. Its own writes revert, and the next eligible slot can still run in declared order with the original sponsor's identity.

A direct public recovery with a 16,777,216-gas transaction supplies at least **16,490,325 gas** at the canonical feed implementation entry. The largest registered batch requires **6,180,548 gas** at the later dispatch-entry sample. Thus every admitted batch fits if its successful recovery prefix spends at most **10,309,777 gas** through that sample. The theorem covers every possible ordinary failure and success pattern within the batch. It does not interpret a low gas limit chosen by a third-party settler as an entitlement to completion.

## Ordinary error encodings

The native Solidity AST census covers the first-party production contracts, excluding the separately imported OpenOracle tree and test contracts. Among 762 reason-bearing require and revert sites, 761 use string literals. The single private dynamic reason has exactly two call sites with literal arguments. The longest reason has 91 UTF-8 bytes. Solidity Error(string) uses 68 overhead bytes plus the word-rounded string, hence at most 164 bytes. Empty and exceptional failures return zero bytes and Panic(uint256) returns 36. The imported SafeCast errors use at most two static words, for at most 68 bytes. The Ledger wrapper, DelegateCall and canonical clone propagate the exact child revert bytes. The SafeERC20Ops helper replaces a failed low-level transfer with its own fixed literal.

The origin distinction matters. An external view such as a selected collateral token's balanceOf can propagate its own error through an ordinary Solidity high-level call. The registry does not constrain the error encoding of arbitrary third-party code. The result covers errors originating at the enumerated checks, compiler failures, fixed-width imported arithmetic errors, and their propagation. Whether a separate dependency that fails is in that domain depends on its actual error encoding. The source census also identifies the assembly forwarding sites and the fixed Multicall errors; it does not classify an unknown forwarded payload by its wrapper.

## Public gas budget

The calculation uses an ordinary account transaction to the feed clone with 36 bytes of recoverReport(uint256) calldata and no access or authorization list. The data-floor envelope of 22,440 gas covers all possible byte values. The clone's prefix through its cold DELEGATECALL costs at most 2,636 gas, including copying two words and expanding memory. The arithmetic rounds this to 2,700 and applies EIP-150. The clone retains enough gas for its 33-gas success epilogue with zero return bytes. [EIP-150](https://eips.ethereum.org/EIPS/eip-150) · [EIP-2929](https://eips.ethereum.org/EIPS/eip-2929) · [EIP-7623](https://eips.ethereum.org/EIPS/eip-7623) · [EIP-7825](https://eips.ethereum.org/EIPS/eip-7825)

For a prefix bounded by P gas and a registered budget R, put N = P + R + 180,548. A sufficient transaction limit is 22,440 + 2,700 + N + floor((N − 1) / 63). This fits the Osaka cap for every R up to 6,000,000 and every P up to 10,309,777. The later theorem applies the strict operation gas guard after an arbitrary prefix of completed, failed or skipped slots. The [Dispatch proof](../Dispatch/README.md) identifies the slot, stored sponsor and sender at each wrapper boundary.

## Attainability and scope

The positive witness uses the repository's existing accepted-report recovery at the configured base-fee ceiling. It registers both the maximum batch budget and a 5,900,000-gas withdrawal allowance, then recovers through the public clone at the Osaka transaction cap. The full production build is compiled in temporary storage. The replay compares the deployed feed implementation with the audited template, masking only compiler-declared immutable operands. The withdrawal, resulting sponsor principal, accepted report and timestamp all match the existing owning test's assertions.

| Production execution point | Gas |
| --- | ---: |
| Feed implementation entry | 16,491,605 |
| Through batch-entry GAS, including the sample's cost | 439,474 spent |
| Available at the batch-entry sample | 16,052,131 |
| Entire implementation frame | 600,571 spent |
| Transaction receipt, after applicable refunds | 531,644 used |

The private batch mapping is referenced only by registration, completion's nonempty test on selected rejection paths, and dispatch. Before its entry GAS, dispatch reads only the batch length to distinguish zero from nonzero. No operation payload, allowance, price range, or deadline is read. Consequently changing the nonempty batch alone, with the other inputs, return values, state and access costs of the measured prefix fixed, gives the same prefix cost. The referenceFamily theorem allows 610,000 gas for this prefix and every admitted operation list. This establishes attainability across batch shapes at that normal recovery cut.

Across other reachable report and accounting states, a successful recovery's prefix may include the shared price update, settlement-book work, stream checkpoints, fee allocation, index observation and nested calls. Their costs depend on the protocol state. Registration alone does not establish a uniform 10,309,777-gas bound on that whole path. This package establishes a cap-feasible sufficient limit and an actual maximum-budget execution. Universal reachability for every protocol opening and unknown external revert data remain unproved. The source's minimum batch-entry check also has a separately documented, larger domain of sufficiency for ordinary small or longer schedules in BatchWindow.

## Replay

From the repository root with its locked dependencies installed, native solc 0.8.35, and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv31/OrdinaryRecovery/replay.py --solc /path/to/solc-0.8.35 --lean /path/to/lean-4.36.0
python3 -IB formal/solidcore/inv31/OrdinaryRecovery/witness.py --solc /path/to/solc-0.8.35
```

The second command uses the repository's pinned Anvil with step tracing. An isolated project already built through solidity/ts/compile.ts may be reused with --built-project. The runtime digest check applies to both modes.
