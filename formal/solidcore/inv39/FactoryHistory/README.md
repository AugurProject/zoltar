# INV-39 canonical child factory history

A committed canonical child has one initialization receipt. Its target is
the token installed at the actual registry key, and its immutable owner and
initializer caller are the same nonzero Zoltar address. At every installed
prefix, theoretical supply minus circulation equals the initialization
snapshot minus the sum of successful committed mints. The sum is bounded by
the snapshot. Each mint consumes its amount from that difference. A burn
lowers both counters by its amount, and all four transfer entries preserve
both counters.

`FactoryHistory.lean` checks the vacant-to-installed transition, the
persistence of the installation receipt, and the registry-targeted call
transitions. `firstSplit` composes installation and the first mint.
`reusedSplit` uses the address in the existing receipt and leaves its
metadata intact. `committedChild` projects the history to the published
Current model and applies its headroom proof. The prefix movement lemmas
compose Current's balance validity, burn, and transfer proofs.
`Examples.lean` checks a first split, reuse at the same key, a later burn,
idle steps, and exclusion of a second installation and an unauthorized mint.

`RegistryStep` stores installation receipts by actual universe key and token
state by account. Installation writes both maps, and a call through the
registered receipt writes only its target account. For a foreign key,
`RegistryStep.foreignFrame` derives equality of the tracked child projection
(including its full receipt and modeled token state) and equality of the
tracked mint tally. `RegistryHistory.project` uses that framing to apply the
one-key history results to a keyed history. The two-key example interleaves
installations and mints, projecting the tallies `[4]` and `[5]` and the
remaining headroom of 6 and 7 for the respective children.

## Source and execution premises

The replay binds the complete 15-file Solidity closure and the 23-token-entry
ABI census through the published Current binder. It additionally checks exact
resolved factory call-site counts, the registry token writes, the parent
snapshot assignment, and the theoretical and circulating supply assignments.
The fresh split branch and the subsequent mint use the same local registry
key. The registry census resolves local storage pointers by declaration ID,
including chains and reassignments, and counts whole-row and token-member
writes. It joins possible alias roots across branches and rejects unresolved
storage bindings, storage-reference parameters, and inline assembly in
Zoltar. The replay also compiles a temporary source copy with an extra
`reputationToken` write through chained storage pointers and refreshed
pins, and requires the census to report the extra write.
The pinned source bodies establish the execution interpretation below.
The replay proves the Lean projection and its consequences. Translation from
EVM executions into that projection is a source-level argument.

- Fix a successfully constructed canonical Zoltar deployment and one actual
  nonzero uint248 registry key. Key zero is occupied by the external genesis
  token. For a creation at the tracked key, the key is the low 248 bits of
  `keccak256(abi.encode(parentUniverseId, outcomeIndex))` as used by Zoltar.
  Equality and reuse are at this actual key, including repeated loop entries.
  Distinct parent/outcome inputs can in principle select the same key. On
  reuse, the split selects the registered token, even in that case. The
  initialization cap is the uint256 snapshot read for the parent at actual
  creation. No cap economics or minimum cap is required.
- The factory address is the actual address of the executing Zoltar account.
  The child address is the nonzero address returned by the successful
  CREATE2 from that account, with the key zero-extended to bytes32 as salt
  and the exact deployed ReputationToken init code plus ABI-encoded Zoltar
  address as constructor argument. Equivalently it is the low 160 bits
  of the standard CREATE2 hash of prefix byte `0xff`, deployer, salt and
  init-code hash. The Lean address field represents that observed result.
  Successful creation requires EVM account availability and fresh storage.
  In particular a candidate colliding with an already installed live token,
  the factory, or the pre-existing genesis token cannot install another
  token there. The model requires ordinary code and immutable persistence
  and caller authentication for these accounts. It uses no global
  injectivity premise for either hash. The keyed model uses one factory
  owner and a shared CREATE2 result function of the actual key, reflecting
  fixed deployer and init code. Each install supplies freshness with respect
  to every foreign installed target. Each invocation supplies separation
  of its registered target from every foreign installed target, as follows
  in execution from fresh installations and persistence without row
  replacement. The Lean frame uses these account facts and key inequality.
  The registry model contains canonical child rows, with genesis handled
  in the source interpretation.
- In the fresh branch, construction makes Zoltar the immutable owner.
  Zoltar calls `initialize` on the returned address before storing it in
  the registry. Neither child construction nor initialization makes an
  untrusted external call. The registry write installs the same address.
  The reused branch reads the nonzero row and skips deployment. The only
  initializer site targets a fresh creation result. No arbitrary forwarding
  or delegated execution in the pinned factory can impersonate this call.
  The persistent token address in the tracked row rules out a second install.
- The committed observation records successful subcalls in execution order.
  A split that creates a token contributes an install followed by mint only
  if its enclosing execution commits. This applies also to repeated
  iterations and to preparation through `prepareAndSplitMigrationRep`.
  Reverted and rolled-back effects contribute no install or mint. Idle
  edges can represent those omitted effects and operations outside the
  slice. Foreign canonical child operations enter the keyed history with
  their actual key, and projection derives their idle edges. The direct factory routes into a canonical child burn are
  `forkUniverse`, `burnRep`, and `addRepToMigrationBalance` via
  `_burnRep`. The external genesis route is a fixed ERC20 transfer path.
  An idle edge requires that nothing in the tracked projection survives
  the operation.
- Use separation of the actual physical keys as required by the projection.
  In Zoltar, writes to other universe fields, rows, mappings, arrays and
  counters must preserve the tracked registry token word and the snapshot
  read except at their intended writes. In the child, separate the two
  supply words and actual balance keys from each other as appropriate and
  from other written keys, including allowance, authorization, and string
  storage. Storage in distinct contract accounts is separate. These
  premises permit framing away unrelated writes. The Lean model does not
  evaluate Solidity storage hashing or check EVM transaction feasibility.
  Fork, outcome-validation, migration-credit, signature and other execution
  guards still apply to actual successful executions.

## Replay

Run the package's `replay.sh` with Lean 4.36.0 and native solc 0.8.35 on
PATH, or supply `LEAN` and `SOLC`. It also uses Bash, Python 3 and ripgrep.
It builds the small Current arithmetic closure and the factory proof and
examples in a temporary directory. The audit checks all INV-39 declarations
in that closure against the strict allowlist `propext`, `Classical.choice`,
and `Quot.sound`. No SolidCore checkout or historical execution suite is
required.
