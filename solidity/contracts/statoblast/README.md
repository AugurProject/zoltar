# Statoblast Protocol Contracts

This directory implements the Statoblast prediction-market layer described in the repository README: question ledgers, escalation, fork migration, collateral repair auctions, share tokens, factories, and the OpenOracle integration.

The `statoblast` path is canonical because Solidity source paths are embedded in generated artifact identifiers and linked documentation. Treat any future path rename as a dedicated artifact migration: regenerate the untracked artifacts, update handwritten imports that consume renamed generated identifiers, and update compiler warning paths, tests, and documentation links together. Source moves can also change compiled creation code and deterministic deployment addresses; regenerate the deployment manifests and verify runtime hash pins against local deployments.

`Multicall3.sol`, `WETH9.sol`, and `openOracle/OpenOracle.sol` are externally sourced compatibility contracts and remain immutable under the repository rules.

## Layout

- `questions/`: question ledgers and question-specific fork migration.
- `escalation/`: the escalation game, its storage and types, custody, calculations, carry, deposits, and settlement.
- `securityPool/`: the pool entry point, module wiring, and pool utilities. Subdirectories group capital accounting, settlement, commitment indexes and persistent maps, reporter accounting, admission policies, fork coordination, and repair auctions.
- `oracle/`: Statoblast's shared price feed, report callback, and price types and math.
- `libraries/`: outcome encoding, delegate calls, and bound-clone primitives shared across domains; `libraries/bindings/` groups named configuration schemas into capital, question, oracle, pool and settlement domains.
- `factories/`, `interfaces/`, and `tokens/`: deployment factories, consumer-facing contracts, and share-token implementation and encoding.
- `openOracle/`: the imported OpenOracle tree; `WETH9.sol` and `Multicall3.sol` also retain their compatibility paths at the root.

Capital and settlement storage stay beside their ledgers, books, and delegates so shared-storage boundaries remain visible.
