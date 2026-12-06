# INV-49 genesis funding

Baseline `4fcfefef47760a989745423f0fa8c5d182ebbcfd`. [The committed-route theorem](GenesisFunding.lean) starts at unforked universe zero and follows the authenticated wrapper call through reporter admission and seal.

- A pre-fork `burnRep` sends REP to the fixed burn address and accumulates the amount in `burnedGenesisAttoRep`. The history lemmas recover the sum of those amounts, its credit to the burn address, and the unchanged ERC-20 supply. [Zoltar.burnRep and _burnRep](../../../../solidity/contracts/Zoltar.sol#L161-L184)
- The opening protocol supply is `S = external theoretical supply − accumulated pre-fork burns`. Funding and approval preserve the theoretical getter observations, so both reads yield the threshold `T = ceil(S / forkThresholdDivisor)`. Zoltar snapshots `S` before setting fork time. The admission transfer reduces the frozen supply to `S − T`, credits migration by `T − H`, and seeds the children with `S − H`, where `H = floor(T / forkBurnDivisor)`. Subsequent genesis reads use the frozen supply. [Zoltar supply getter and fork](../../../../solidity/contracts/Zoltar.sol#L97-L158)
- With visible escrow `E > 0`, the payer funds `D = max(0, T − E)`. The payer allowance decreases by `D` unless the token implements the repository ERC-20 maximum-allowance exemption. The reporter approves exactly `T` for Zoltar, which consumes that allowance when it transfers REP to the burn address. The seal converts the remaining live inventory `R` one-for-one, with a second exact approval and transfer when `R > 0`. The final reporter-to-Zoltar allowance is zero in both branches. The burn address gains `T + R`, ERC-20 total supply stays constant, and protocol frozen supply ends at `S − T − R`. [Reporter admission](../../../../solidity/contracts/statoblast/SecurityPoolReporterLedger.sol#L207-L233), [reporter seal](../../../../solidity/contracts/statoblast/SecurityPoolReporterLedger.sol#L260-L278), [native seal conversion](../../../../solidity/contracts/Zoltar.sol#L229-L239)
- The same trace yields the stored haircut flag, visible balance `max(E, T) − H`, unchanged claims, and unchanged stored question and visible balance at every other key. It uses CanonicalFunding’s snapshot publication and maturity projection. [Wrapper](../../../../solidity/contracts/statoblast/QuestionForker.sol#L35-L45), [INV-49](../../../../docs/reference/invariants.html#inv-49), [CanonicalFunding projection](../CanonicalFunding/CanonicalFunding.lean)
- The live maturity pass and the first seal read the same pool tick. The live read converts the current block timestamp while the universe is unforked. The seal converts the fork time that Zoltar just wrote from that same block timestamp. The live pass processes deadlines strictly below the tick. Admission can change the triggering question’s finality balance only at its still-live deadline, or skip the finality update when the deadline is zero, so the first seal adds no maturity checkpoint. [Reporter clock and maturity](../../../../solidity/contracts/statoblast/SecurityPoolReporterLedger.sol#L274-L335), [coordinator clock](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L156-L178)
- [The wrapper activation corollary](GenesisFunding.lean) starts with the first seal’s migration credit equal to live inventory. It takes an explicit frame across the coordinator’s capital and settlement work for the sealed reporter book, migration credit, token state, and genesis counters. The reporter reseal skips maturity in `_sealBook`, then `_sealFork` reads the credit, checks coverage, and computes a zero remainder. The approval and burn branch is skipped and the modeled state is preserved. The Solidity path still emits `ReporterForkFrozen`. [Coordinator activation](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L195-L213), [reporter seal](../../../../solidity/contracts/statoblast/SecurityPoolReporterLedger.sol#L260-L278)

## Token and execution boundary

`TokenBehavior` is the behavioral interface for a deployer-supplied token. It requires a well-defined theoretical getter at each modeled checkpoint and stable values across successful funding and approval. The funded checkpoint models that value without adding a Solidity getter call. A declared successful distinct-account transfer must debit the sender, credit the recipient by the same amount, leave the ERC-20 supply and other balances unchanged, and apply its declared maximum-allowance rule and subtract from finite allowances to the exact sender/operator slot while framing other slots. A successful approval must overwrite only the named owner/operator slot. Calls must succeed under the optional-return convention and preserve the linked protocol trace, including its registry, reporter book, and supply-counter observations. The proof is conditional on this interface for other implementations, outside the configured REPv2 case below. [SafeERC20Ops](../../../../solidity/contracts/SafeERC20Ops.sol)

For deployed repository `GenesisReputationToken`, `deployed` uses its immutable constructor allocation as the getter and the published INV64 inherited ERC-20 transition with the actual operator and recipient. `deployedMove` proves the effects for independent operators and destinations using the ordinary distinct-holder pair bound and total-supply word bound. In particular a native burn uses Zoltar as operator and the fixed burn address as recipient. [GenesisReputationToken](../../../../solidity/contracts/GenesisReputationToken.sol#L10-L35), [ERC20](../../../../solidity/contracts/ERC20.sol), [INV64 token model](../../inv64/CanonicalRescue/CanonicalRescue.lean)

The source-level projection takes a successful canonical wrapper path, its word and authorization checks, distinct ordinary participants, the shared pool clock observation, the first seal’s lack of a new checkpoint, and its post-maturity live inventory as premises. The activation corollary covers executions that reach the coordinator’s reporter call. Coordinator capital and settlement state, question-ledger system state, and event logs are outside the modeled state. `PreBurns` represents consecutive tracked pre-fork burns. The main theorem can also start from the accumulated counter read directly at the fork checkpoint. Persistent map internals, compiler-to-EVM refinement, and reachability through the full escalation-game economics are outside this projection.

## Configured mainnet REPv2 after its parent fork

The Yes and No profiles in the mainnet manifests use external REPv2 tokens.
Their `transferFrom` calls `_transfer` first and then subtracts the amount from
the sender/operator allowance, even at the maximum word. The sender subtraction,
recipient addition and allowance subtraction are checked. The REP logger calls
the bound Augur contract, which checks the registered universe and token, reads
the token address through a view and emits events. Its successful path preserves
the token balances, supply and allowance. The published [token identity
evidence](../../inv64/README.md#genesis-rep-transfer-evidence) records these
bindings and the limits of the deployment evidence.

For a token with a nonzero parent universe, when Augur time has reached the
parent's fork end, `getTotalTheoreticalSupply()` returns ERC-20 total supply.
On this getter arm both funding and approval preserve the threshold input.
[ExternalRep.lean](ExternalRep.lean) instantiates the public admission theorem
with this read and the checked REPv2 writes. It derives the same payer debit,
triggering balance, claim frame and other-question frame for both allowance
conventions. The REPv2 example starts with the maximum payer allowance, pulls
eight, and derives the final allowance and the sixteen-unit triggering balance.

Application to a particular call requires the installed token, universe and
logger identities and the completed-parent-fork getter arm at that call. The
manifest gives the configured token address. A source-record comparison
alone cannot establish those transaction-time observations. Arbitrary external
genesis tokens still need their own transfer and getter evidence.

## Focused replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/GenesisFunding/replay.sh
```

The driver compares the current INV-49 clause and operative admission source
files, then rebuilds the inherited compiler projection in a temporary Git
archive of the original baseline. At `007d38df2d` the runner also compiles the complete merged Solidity input tree and checks the admission, ledger, rescue and token dispatch expressions against its AST. The current and archived binders must emit identical Lean constants and rescue arithmetic. The merged pool constructor constrains collateral decimals and the minimum outcome rate. Both current manifests select new factory addresses and retain their configured Zoltar and REPv2 addresses.
The driver checks the genesis call and storage-write order in the solc AST, and binds ERC-20 dispatch and the inherited admission projection. It compiles the necessary Lean imports in temporary storage and checks the exported theorem axiom reports, including the activation corollary, against an allowlist. The three [examples](Examples.lean) each perform a pre-fork burn of 10 from an allocation of 110 and derive threshold 20. They exercise covered escrow and a positive seal conversion, then a shortfall of 8 with finite and maximum payer allowances and a zero first-seal remainder. All three use live and seal ticks of 5 with no local maturity checkpoint to append. The covered fixture also exercises activation resealing after its first seal converts 5 and brings migration credit to 21.

To verify the REPv2 source and runtime records separately, run
`python3 -IB formal/solidcore/inv49/GenesisFunding/check-external.py`. For
offline verification, pass `--records DIRECTORY` containing the Blockscout
JSON responses named by checksum address with suffix `.source` for the
two tokens and two universes, and `augur.source` for their shared logger.
The checker verifies the pinned digests and both manifests’ Zoltar and factory addresses and constructor bindings in either mode.
