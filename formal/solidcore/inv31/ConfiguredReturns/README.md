# INV-31 return sizes for configured WETH pools

A canonical capital-ledger sponsor operation returns **zero bytes on success and at most 164 bytes on failure** when the pool uses the configured WETH on mainnet or Sepolia. This covers the Yes and No deployment profiles, with the corresponding genesis REP or a Zoltar-deployed child REP. The bound applies to each call, including calls before the failure of interest and any later failures. Combined with [AfterFailure](../AfterFailure/README.md), it discharges the 512-byte return-data premise for the entire batch on these installations.

The composed Lean theorem `configuredSuffix` uses one list for the registered allowances, measured opcode intervals and typed outcomes. It identifies the failed slot by its concrete failure, computes each copy charge from that same slot’s return size, and derives its memory-expansion ceiling from its input and return sizes. The registered budget and positive allowances bound the slot count and forwarding margins. From those intervals the theorem derives the cold and warm gas bounds and completes the suffix from the original entry guard, including the final feed cleanup. The replay checks the production bytecode and allocator census that supply the interval bounds. The source-to-interval correspondence remains a static audit.

## Sources of failure data

The replay follows all 12 selectors allowed by the feed, the authenticated wrapper's modifiers and self-call, internal function references, delegate payload selectors and external interface calls. It resolves 14 interfaces against canonical constructor, initialization and registry bindings. The resulting graph contains 223 declarations and 494 edges between first-party and imported declarations. Token boundaries are listed separately. Running with `--edges` exports the graph for inspection.

| Boundary | Outward result |
| --- | --- |
| Canonical ledger, fee streams, commitment index, lifecycle and repair auction delegates, repair auction and engine, pool, services, settlement and book, fork coordinator, factory, feed and Zoltar | The first-party reason and imported math-error census bounds local revert encodings at 164 bytes. Compiler panics use 36 bytes. An exceptional halt returns zero. The reachable raw external calls are the authenticated ledger self-call, the delegate helper and the token adapter. |
| OpenOracle | The only reached member is the generated getter for the public storedGame mapping. It returns static fields to its caller. It calls no external contract and defines no user-provided revert string. |
| REP transferFrom and transfer | Deposits and withdrawals use SafeERC20Ops. On a low-level false return the adapter raises its own fixed error. A failure to allocate or decode within the bounded child likewise returns a local compiler or exceptional failure. A mainnet REPv2 logger or another dependency below the transfer cannot propagate its raw bytes through the adapter. This applies equally to both genesis and child REP. |
| WETH transfer and balanceOf | The transfer follows the same adapter. Collateral.send directly reads balances before and after transfer. Mainnet's verified WETH9 exposes the public balance mapping. The Sepolia deployment artifact has the same executable prefix, with distinct Solidity metadata. In each complete runtime every one of the 14 REVERT instructions immediately follows PUSH1 0 and DUP1. Any WETH revert therefore carries zero bytes. |
| Delegate, wrapper and clone | The delegate helper reverts with exactly the child's bytes. The wrapper propagates an inner failure and returns no bytes on success, including when the inner function returned data. The canonical clone forwards the outcome. The main production compilation checks this zero-length success arm. |

The manifest check recompiles SecurityPool with the repository's production settings and compares its creation-code hash with the factory constructor word in each profile. It also checks the configured OpenOracle, Zoltar, pool feed factory and nine module-deployer constructor addresses. The capital clone binds REP from Zoltar for its universe. The fork coordinator supplies the branch's installed auction, whose constructor deploys its engine. The sponsor controls arguments to the allowed operation, including payout recipients, but cannot select a substitute operation target.

The conclusion applies to installations matching those manifests and canonical module code, with the pool creator selecting the configured WETH. Repository manifests also permit creators to choose other collateral. A different token needs its own bound on any failure of the directly called balance getter. This package makes no claim that every configured deployment presently exists onchain; installation authenticity remains the deployment assumption A23. The implementation-frame and transaction scope is described in [AfterFailure](../AfterFailure/README.md).

## Replay

From the repository root with its locked dependencies installed, native solc 0.8.35 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv31/ConfiguredReturns/replay.py --solc /path/to/solc-0.8.35 --lean /path/to/lean-4.36.0
```

The replay fetches the pinned mainnet WETH verification record through the existing INV-64 reader. For an offline replay pass `--records DIRECTORY` containing the cached file `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2.source`. Both modes check the source and runtime digests. The Sepolia WETH creation code and runtime hash come from the repository's deployment artifact.
