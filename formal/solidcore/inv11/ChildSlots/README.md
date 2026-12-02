# INV-11 · Child slot ownership and gross cash

[ChildSlots.lean](ChildSlots.lean) projects one coordinator's global branch
storage from construction through a finite committed prefix at
`62fe9e7f1b0c558404bf40e590773a0c80cd72fc`. For covered requests whose
truncated native keys separate distinct sources, a prepared slot belongs to
the requesting source. Preparing leaves its counters intact, a fresh slot has
zero counters, and a source with no prior choices has zero branch counters
and zero assigned cash even after other sources choose. A foreign prepare or
choose preserves the target's preparation record, three branch counters and
source assigned cash.

The projection theorem handles arbitrary interleavings. Filtering the
committed events by source gives the [GrossShare](../GrossShare/GrossShare.lean)
trace at every covered child key. The composition proves that the global
branch's chosen commitment is the keyed export sum and that its gross
`parentCash` is the frozen cash times that sum divided by frozen commitment,
rounded down. The pair agrees with the published INV-11 allocation.

## Source correspondence

- **Native key.** `getChildUniverseId(parent, outcome)` delegates to
  `UniverseIds.child`. Its ABI preimage is the 32-byte big-endian unsigned
  parent word followed by the 32-byte big-endian unsigned outcome word.
  Keccak-256 is interpreted as a big-endian word and the cast keeps its low
  248 bits. The fork question and timestamp do not enter the key.
  [Zoltar.sol](../../../../solidity/contracts/Zoltar.sol#L186)
  [UniverseIds.sol](../../../../solidity/contracts/UniverseIds.sol#L5)
- **Source identity.** The source is the native universe ID in a single
  canonical pool, coordinator and Zoltar instance. Native `forkUniverse`
  guards the zero timestamp sentinel and records the positive timestamp
  and question in that universe. Native deployment initializes a child
  with zero fork time and records native parent and outcome. Questions are
  global and a question can recur across sources. The coordinator freezes
  by universe ID. On the first freeze it checks native fork time and the
  pool clock's readiness, then records the frozen snapshot. Readiness is
  installed for the configured pool origin during setup and for a prepared
  child on finalization. The cached freeze inherits the earlier checks.
  [Zoltar.sol](../../../../solidity/contracts/Zoltar.sol#L128)
  [Zoltar.sol](../../../../solidity/contracts/Zoltar.sol#L192)
  [SecurityPool.sol](../../../../solidity/contracts/statoblast/SecurityPool.sol#L156)
  [SecurityPool.sol](../../../../solidity/contracts/statoblast/SecurityPool.sol#L206)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L198)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L335)
- **Prepare and reuse.** `choose`, `prepareBranch` and `startBranch`
  freeze the source before `_prepare`. The unprepared non-origin
  `ensureReady` path reads the native child's stored parent and outcome,
  requires a deployed token, freezes the parent and checks the key returned
  by `_prepare` against the requested child. `_prepare` indexes the global
  branch mapping by native key and returns immediately if prepared. The fresh
  path registers the child clock, calls the pool, and records parent,
  outcome, preparation status and inherited fixed root. The pool uses the
  same native key, requires an empty capital-ledger slot and deploys native
  REP only when absent. On deployment the native fork-question outcome
  check applies. An existing token skips deployment, and a prepared branch
  skips the entire pool call. `preparedBy` projects the first recorded
  parent and outcome. Same-source key aliases share the first record and
  the counters.
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L216)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L241)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L381)
  [SecurityPool.sol](../../../../solidity/contracts/statoblast/SecurityPool.sol#L284)
  [Zoltar.sol](../../../../solidity/contracts/Zoltar.sol#L192)
- **Writers.** Constructor setup registers the origin clock and leaves the
  projected mappings at Solidity defaults. Only `_prepare` sets the
  branch's prepared flag, parent and outcome. Only `choose` writes
  `chosenBacking`, `chosenCommitment`, `parentCash` and
  `forks[source].assignedCash`. It reads prior gross cash, updates the
  child counters, computes the new gross cash, adds the delta to the source
  and imports the position into the child. `_start` and `_finalize` read
  the parent, outcome or allocation and write other fields. A call to
  `ensureReady` that finds the branch prepared has no projected write.
  Freeze, source migration and recovery also leave these fields alone.
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L79)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L114)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L227)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L280)
  [SecurityPoolForkCoordinator.sol](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L397)

## Premises

- Supply the complete committed projection from fresh coordinator storage.
  Each event represents the corresponding successful prepare, choose or
  frame-preserving action above. A transaction that reverts contributes no
  writes. The frozen observations, exports, positive denominator and
  successful checked arithmetic use the published GrossShare source
  correspondence. The Lean model checks the projected transitions. It
  does not refine deployed EVM storage or prove transaction admission.
- `nativeDomain` intersects explicitly scoped requests with ABI widths,
  positive canonical fork time and pool readiness. Use the actual prepared
  and allocating requests in the prefix plus the keys queried by the
  theorem. A source must have passed readiness and fork checks by its
  first committed freeze. A covered outcome is a raw `uint256`, including
  on reuse paths. The domain imposes no general native outcome validity
  requirement on those paths.
- `Separate nativeKey domain` requires unequal **low 248-bit** hashes for
  covered requests with different source IDs. This is a trace-local
  hypothesis, including all requests that can install or reuse the slots
  in scope. It requires neither distinct outcomes within a source nor
  global hash injectivity. ABI word encoding and the native deployment
  occupancy guard do not establish truncated-hash separation. The
  hypothesis is an ordinary theorem parameter. The result establishes
  ownership of coordinator accounting across sources. This does not establish native token provenance for any alias. Even a token
  deployed by a different source outside this coordinator trace can already
  occupy the key: `prepareForkChild` calls `deployChild` only for an empty token slot.

## Focused replay

Use Python 3.9+, Lean 4.28.0, native solc 0.8.35, Chromium and the built
SolidCore checkout with its Lake dependencies. The paths can point to
any installation. The tested shared checkout was SolidCore commit
`6f899b80263ba63aa69b46aed4907c9e37e0b06e` with its pinned EVMYul dependency.

```sh
python3 -IB formal/solidcore/inv11/ChildSlots/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 --solidcore /tmp/i50-final-apply
```

Replay checks the published GrossShare files against the Git baseline, runs
the pinned Solidity input and existing typed source checks, then recompiles
the local proofs in temporary storage. It verifies the SHA-256 identities of the six loaded modules supplying the native key encoder, word normalization and Keccak computation against the tested build. The new theorem audit allows only
Lean's standard foundations. The examples kernel-check an asymmetric high-bit ABI
vector for the truncated native Keccak key and an interleaved two-source
accounting trace with preparation reuse and cumulative rounding.
