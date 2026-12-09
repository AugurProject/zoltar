# INV-59 installation

> **Historical only.** Main `4e35331bcc` replaced the Services cash queues modelled here with settlement-owed
> capital fees and the capital ledger's burn queue, and rewrote the INV-59 catalogue text. The current-source
> proof is [Main](../Main/README.md). This tree is kept as a record of the earlier design and is not evidence for
> the current clause.

Baseline `20b89dd32a7ea763ceaf71ad7c4e92277aaf2b48`.

`Installed` relates decoded installation observations to successful creation
and initialization results. The source projection starts with the pool
constructor's selected deployers, configured collateral and origin universe.
It carries the returned Services into the pool's immutable reference, the
returned Settlement into the pool's storage and initialization receiver, and
the returned book and Services into Settlement's initialized state. Settlement
reads the collateral from the pool when it is created and authorizes the
installed Services to withdraw its fee queue.

The origin setup and the coordinator's separate child preparation each run
`_createCapital`. `Installed` checks the coordinator-to-pool
`prepareForkChild(parent, outcome)` edge and the pool-to-configured-Zoltar
`getChildUniverseId(parent, outcome)` edge against the same parent and
outcome. The child registry key comes from the decoded Zoltar return.
Both use the pool's capital
implementation with its pool and lifecycle immutables. The packed-read lemmas
recover the universe and REP token from the capital clone suffix and the
ledger authority from the index clone suffix. The index deployer initializes
the index clone it just created. The pool initializes the returned ledger
with that index and the installed Services and coordinator, then writes
the same ledger under its universe key. The registry theorem checks the origin
after setup, the empty child key before preparation, and both keys after the
child write. The child's import call uses the child creation return.

The same installed ledger is the delegatecall execution context, the caller
authorized by the index, and the caller of Services. Services resolves
Settlement through its pool and calls as Settlement's authorized Services.
Services and the ledger resolve collateral through that pool, and Settlement
uses its own matching immutable. The model selects the child ledger by its registry lookup, resolves the logical EntryReads leaf words at the installed
index, and selects balances by the configured token. The fixture evaluates a
child claim with Settlement-to-Services funding, Services-to-child funding,
and child-to-recipient delivery. It checks the origin's assignment remains
intact. Changing the child initializer receiver, registry write, or index
authority to the origin identity falsifies the installation relation.

## Evidence boundary

`Installed` and `decoded_claim` establish equality in the decoded model.
`Corresponds` adds checked equalities for deployment, checkpoint and code.
`ChildClaimAt` binds the externally addressed ledger to that registry entry.
Solidity executes `claimEarnings` on the addressed ledger. The registry lookup
is a check on the model’s deployment evidence. `corresponding_claim` uses that
check to derive the payout at the observed target. Applying it to chain execution requires independent attestation of
the following inputs:

- Authenticate the historical pool creation by chain ID, creation block hash,
  transaction hash, CREATE trace index and pool address. Authenticate the
  committed setup and child preparation frames and their decoded arguments,
  caller/receiver, CREATE returns, Zoltar and REP reads, initializers and
  registry observations. Verify their order and membership in the same pool's
  history through the execution checkpoint. Authenticate the checkpoint by
  chain ID, block hash, transaction index and execution step.
- At that checkpoint, bind the required module addresses to the independently
  built runtime reference images. Reconstruct the images from the reviewed
  artifacts with linking and constructor/immutable values taken from
  independently verified creation and configuration data. Verify pool and
  coordinator bindings, configured deployer targets (including the coordinator
  interface dispatch), Services and Settlement authorities, the book authority,
  the implementation and lifecycle immutables, and the index implementation
  and initializer. Check executed dependencies on the attested path, including
  the stored creation code carriers at creation time where used. Verify the
  origin and child ledger forwarders, their exact implementation targets and
  packed universe/REP suffixes, and the index forwarders with their exact
  implementation targets and ledger-authority suffixes. The Lean relation
  constructs and compares the four clone images directly.
- Verify that the configured collateral address has the exact compiled
  `contracts/statoblast/WETH9.sol:WETH9` **deployed bytecode** at the
  checkpoint. Replay uses native solc `0.8.35+commit.47b9dedd`, the main
  profile (via IR, Osaka, optimizer enabled with zero runs, metadata hash
  none and CBOR disabled), and requires Keccak-256
  `0x664399615dc3e489416583855e1125048c92043bc544f20dc1de8f1a78106b20`.
  Lean compares the entire compiled image. The repository CREATE2 recipe is
  one provenance path, provided its creation and checkpoint code can both be
  authenticated. Independently deployed WETH can qualify with the same exact
  checkpoint code and the attested pool configuration.
- Establish from the claim trace that the ledger’s reentrancy guard and
  accounting checkpoint succeeded, the lifecycle delegate ran in the ledger
  context, the recipient passed validation, and owner settlement reached the
  modeled payout boundary. For example, with a valid recipient and an
  effective owner equal to the repair-auction adapter, `_settleOwner` reverts
  before reading the owner's position. That trace supplies no payout boundary.
  When the owner’s stored position ID is nonzero, including for a retired leaf,
  verify the index claim and intervening checked
  accounting updates succeeded. A persisted payout also requires successful
  return through the enclosing transaction.
- Authenticate the target ledger, caller and decoded recipient from the same claim execution,
  and the storage, index words and token balances used by EntryReads
  at its post-checkpoint and post-touch boundary. The argument inherits its
  ordinary EVM call, delegatecall and rollback assumptions.

The fixture uses synthetic history and runtime data. The runner compiles
source and proves the decoded equalities without querying a chain or verifying
trace provenance, reference-image construction or checkpoint state proofs.
The cached-return regression recompiles a Solidity mutation in memory,
bypasses the source pins, and requires rejection at the typed coordinator deployer and final CREATE bodies.

## Scoped replay

```sh
python3 formal/solidcore/inv59/Installation/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The runner uses native solc 0.8.35 and Lean 4.36.0. It reuses the EntryReads,
CanonicalDelivery and WETH source checks, builds the imported proof closure
in a temporary directory, and audits each local theorem plus the imported
axiom reports.
