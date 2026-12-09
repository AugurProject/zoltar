# INV-64 · In-place liquidation rescue

Baseline main **4e35331bccf864d51559617cd82986ab517b20bc** (previously `de4776bf54`). The
source check accounts for the branch-only INV-35 test harness wrapper
(`solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol`, from `f8787e6eb6`)
by its exact blob ID. The catalogue in
`docs/reference/invariants.html#inv-64` covers an owner depositing REP into
its own live position whose saved maximum healthy price is strictly below
the accepted liquidation price.

## Replay

From the repository root, use Python 3.10+, Lean 4.36.0 and native Solidity
0.8.39+commit.ce47f2c8. Set `LEAN` and `SOLC_039` to the binaries if they
are absent from PATH under the default names.

```sh
bash formal/solidcore/inv64/replay.sh
```

The driver checks the live Solidity source bytes against the baseline Git
tree and type-checks that source set with native solc under the main 0.8.39 compiler profile. It checks ordered
statements of the key functions, including the resolved wrapper calls to
`_deposit`, and checks source clauses on the surrounding route. It emits
the checked arithmetic definitions and constants to scratch space, runs
Lean with warnings treated as errors and checks the axioms of each public
result listed below. Scratch outputs are removed on exit. This package has
no dependencies on earlier proofs.

## Production correspondence

| Boundary | Binding at the baseline |
| --- | --- |
| Canonical ledger and REP | `SecurityPool._createCapital` creates the ledger clone bound to the universe ID (word 0) and `Zoltar.getRepToken(universeId)` (word 1), initializes its index and fee-stream clones, and installs it under `capitalLedger[universeId]`. `repToken()` reads binding word 1. |
| Entries and owner | `deposit` and `depositAndSetHealthTarget` both call `_deposit` under `nonReentrant`. A direct call selects its immediate sender. The canonical feed dispatches each in-bounds operation to the same universe's ledger with the recorded sponsor. `executeReportOperation` authenticates the feed through `onlyPriceFeed`, admits only the ledger's listed selectors, which include both deposit entries, sets the sponsor and self-calls. Only this self-call inherits `reportOwner` through `_capitalOwner`. External callers keep their own identity. |
| Live position | After the open-universe and positive-amount guards, `_deposit` checkpoints collateral fees and settles only the effective owner's position. Index `claim` can release REP only from a retired leaf. The live branch therefore uses the same ID, REP and commitment as the original live position. A cleared pointer takes the free-REP branch and is outside this invariant. |
| Accepted price | `SharedPoolPriceFeed._completeReport` publishes canonical updates by calling its universe's ledger `acceptPrice` directly. The ledger's `onlyPriceFeed` modifier accepts only the pool's registered feed, `factory.sharedPriceFeeds(pool, universeId)`, and invokes the lifecycle delegate, which caches the two rounded prices and the accepted expiry. The rescue uses ledger `isPriceValid`, with strict `block.timestamp < priceValidUntil`. The block at expiry is stale. |
| Commitment and backing | The guard recomputes `maximumHealthyPriceOf(position.rep + amount, position.commitment, securityMultiplierBps())`, with the multiplier read from clone binding word 4, and compares it to the cached pool `conservativePrice`. The lifecycle delegate passes that same price as the index takeover repair price. The model preserves both floors in the maximum-price calculation. At 100% health, inverting them gives the two ceilings in `requiredRepOf`. |
| In-place update and clock | The ledger passes the exact same ID and commitment to `_replace`. The index touches and rekeys the leaf in place, updating its REP and maximum price. Ownership stays on the position. Since the repair price is at least the liquidation price, the fresh successful replacement calls `clearLiquidation`, setting the position's mutation epoch to the current observation epoch. Any effective tree-path health epoch is at most that epoch. `_distressObservation` returns zero for a recovered price or the current effective epoch, so both clock accessors return zero regardless of older timestamp floors. |
| Transfer and failure | The REP call is `safeTransferFrom(owner, address(this), amount)` on the bound token. For the token implementations and distinct accounts covered below, a successful transfer debits the effective owner's wallet and credits ledger custody by the same amount. That owner alone receives the indexed principal. The combined entry can subsequently fail its target check. Either failure rolls back the full ledger call, including checkpoint, replacement, clock and token effects. A sponsored operation bubbles the inner revert to the feed's low-level call, so the feed may record a failed attempt while keeping effects from price acceptance or earlier successful batch items. |

The binding consists of the executable source checks and this source-level
correspondence. Lean checks the transition projection, with EVM rollback
at the ledger-call boundary. It does not derive that projection from
bytecode or prove reachability for the entire protocol. The starting state
for a sponsored attempt is after price acceptance and any earlier batch
items. Clock rollback refers to the same block and price state. Wall-clock
elapsed time can advance independently, and a later adverse observation can
start another interval.

## Genesis REP transfer evidence

This section is historical evidence at `de4776bf54`; `check-genesis-rep.py` reads the
manifests at that commit through Git and is not re-pinned to main. The baseline mainnet
deployment manifests agree with
`MAINNET_GENESIS_UNIVERSES` in
[`genesisUniverses.ts`](../../../shared/zoltar/ts/deployment/genesisUniverses.ts).
Each manifest's factory constructor encodes its Zoltar address, and each
Zoltar constructor encodes its profile's REP address as the second word.
The constructor stores that token for universe zero. The ledger deployer
binds the clone to the token returned by that Zoltar's `getRepToken`.

| Ethereum mainnet profile | Configured Zoltar | Universe-zero REP | Augur universe behind REP |
| --- | --- | --- | --- |
| [Yes](../../../docs/mainnet-deployment-addresses.json) | `0xd9877FD29303f6AB5ecA8Ff326d3E128AE9A436A` | `0xCf6A0A7826fa124B7705d6f3c675eAD76f1e540D` | `0x281171519Fb41540528398d8ED3EA257f0F32A9f` |
| [No](../../../docs/mainnet-no-deployment-addresses.json) | `0x16d9a5eb4bF4846daccF00DD48272ea204ce754a` | `0x2F4005456c2F098358213f01DbE34abDAa2989A4` | `0xbaaD633FAa0E4847A4b66043E3E92102e5800546` |

The [Augur Moon Fork record](https://raw.githubusercontent.com/AugurProject/augur-reboot-website/main/docs/moon-fork-final-record.md)
identifies these as the Yes and No child REP contracts at Ethereum block
25,677,103. The evidence below uses the exact address for each profile.
The pre-fork parent REPv2 at `0x221657776846890989a759BA2973e427DfF5C9bB`
is outside this binding.

For both tokens, the explorer publishes identical verified flattened
`ReputationToken` source and identical deployed runtime. The verification
is partial for the token and universe records. The checks pin the complete
returned source and runtime separately and can compare the runtime bytes
against Ethereum at the fork record's block hash.
[Yes token source](https://eth.blockscout.com/address/0xCf6A0A7826fa124B7705d6f3c675eAD76f1e540D?tab=contract),
[No token source](https://eth.blockscout.com/address/0x2F4005456c2F098358213f01DbE34abDAa2989A4?tab=contract).

- In the flattened source, `ERC20.transferFrom` calls `_transfer` first
  and then `_approve` with `allowances[from][msg.sender].sub(amount)`.
  `_transfer` checks both addresses for zero and uses checked subtraction
  and addition on the two balance entries in order. `_approve` writes only
  the sender-to-spender allowance. On success with distinct endpoints, the
  sender loses exactly `amount`, the recipient gains exactly `amount`, and
  every other balance and total supply stay unchanged. These tokens consume
  allowance even at the maximum allowance value or when the spender equals
  the sender. A revert restores the preceding writes and logs.
- The call chain contains external calls. `ReputationToken.onTokenTransfer`
  calls the constructor-bound Augur logger at
  `0x23916a8F5C3846e3100e5f587FF14F3098722F5d`.
  `Augur.logReputationTokensTransferred` reads its known-universe mapping
  and calls the token's constructor-bound universe through the view
  `getReputationToken` getter. That getter returns a stored token address
  without further calls. The logger checks that address against the
  calling token and runs `logTokensTransferred`, which only emits events.
  The chain invokes no holder, recipient, spender or ledger callback.
  [Augur source](https://eth.blockscout.com/address/0x23916a8F5C3846e3100e5f587FF14F3098722F5d?tab=contract),
  [Yes universe source](https://eth.blockscout.com/address/0x281171519Fb41540528398d8ED3EA257f0F32A9f?tab=contract),
  [No universe source](https://eth.blockscout.com/address/0xbaaD633FAa0E4847A4b66043E3E92102e5800546?tab=contract).
- A nonzero sender can transfer to itself if its balance and the spender's
  allowance cover the amount and the logger succeeds. The second balance
  write reads the already debited slot and restores it. Allowance still
  decreases, and the token still logs the transfer. INV-64's projected
  wallet debit and custody credit apply when the effective owner and the
  ledger are distinct. The ledger's sponsored self-call is an execution
  route that uses the sponsor as effective owner. The storage-alias case
  arises only when the token sender and recipient are the same address.

Run the evidence check independently of Lean and Solidity replay:

```sh
python3 -I -B formal/solidcore/inv64/check-genesis-rep.py
python3 -I -B formal/solidcore/inv64/check-genesis-rep.py --rpc https://mainnet.gateway.tenderly.co
```

The first command checks the baseline manifests and retrieves the
checksum-pinned explorer records. The second also checks Ethereum chain
ID, the observation block hash, all five deployed runtimes, each token's
bound logger and universe, Augur's registration of each universe, and
empty code at each configured Zoltar and factory address at that block.
The storage and callback argument comes from the pinned source review
above. The script validates its inputs and their address bindings.

This evidence covers the configured mainnet token side of each profile.
The manifest addresses describe deterministic Zoltar and factory
configurations. The evidence does not establish a deployed Zoltar, pool,
ledger or successful rescue transaction at those addresses. Sepolia Yes
and No use separate `GenesisReputationToken` stand-ins, and Zoltar-created
child universes use the repository's `ReputationToken`. Those use the
repository ERC-20 path and are outside the external runtime checks.
The repository ERC-20 also restores the balance on a successful self
transfer, and its maximum allowance sentinel leaves that allowance intact.
The constructor's code and theoretical-supply checks also admit other
tokens. For those deployments, exact transfer effects and the absence of
callbacks remain assumptions of the projection.

## Results and assumptions

- `rescue_success` establishes freshness, conservative backing, unchanged
  commitment and position ID, unchanged ownership, exact principal and
  custody credit, zero start and elapsed clocks, and no wallet or principal
  changes for another owner.
- `stale_rollback` and `short_rollback` establish rejection and an unchanged
  projected state at expiry or later and for every amount below the exact
  repair minimum. `threshold_exact` proves that this is the exact threshold
  for the rescue branch once the price is fresh and the other call checks pass.
- `suffix_rollback` covers failure after the guard, such as a failed transfer
  or a rejected health-target update.

The projection assumes a canonical initialized ledger in an open universe,
a positive deposit into a live nonzero-commitment position owned by the
effective caller, a positive security multiplier and oracle uncertainty
below its precision. It assumes canonical reachability of the owner-pointer
and bounded tree-tag invariants. The caller's wallet and ledger custody are
distinct accounts for the transfer frame established above. Natural
numbers describe checked arithmetic when Solidity operations return, and
arithmetic overflow, insufficient funds or allowance, and other call
failures fall under the atomic failure case. Fees and tree shape are outside
the state projection. The accounting prefix may change fees and materialize
lazy tags, and it preserves the live branch's ownership and REP. The
health-target suffix updates only the owner's target and can add checks.

**Catalogue status.** No missing clause was found for the stated pool
repair-price threshold on a live position. There is a separate scope limit
if a stronger owner-specific threshold is intended. Plain `deposit` tests
`conservativePrice` and never tests `ownerConservativePrice(owner)` or the
saved target. An active funded-growth floor may be higher. The Lean example
`funded_rescue` shows a deposit that clears the liquidation price and still fails the
repair check, and a larger deposit that meets the pool threshold exactly
while falling below the owner-specific floor. It is a projected example, with no claim that its full market
state is reachable through report funding. A combined deposit that raises
the target applies the separate owner-price check in the lifecycle delegate.
