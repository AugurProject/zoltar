# INV-64 rescue with configured genesis REP

At universe zero in the Yes and No mainnet profiles, a distressed owner's
successful deposit debits the owner's REPv2 wallet, credits ledger custody,
and reduces the owner–ledger allowance by the deposit even when the opening
allowance is the maximum word. Every other wallet and allowance pair is
preserved, as is total supply. The same operation increases the owner's
indexed REP in place, leaves its commitment and other positions unchanged,
and returns zero from both liquidation clock getters.

[ConfiguredRescue.lean](ConfiguredRescue.lean) composes the ledger's
[distressed-position guard](../Inv64.lean) with the published
[REPv2 transfer](../../inv49/GenesisFunding/ExternalRep.lean).
The ledger is the spender and destination. The source is the effective
owner selected by a direct call or authenticated sponsored self-call.
The checked token subtractions and addition establish exact movement on a
successful return. This transfer uses neither the theoretical-supply getter
nor its parent-fork timing condition.

The price must be fresh and the resulting position must meet the pool's
conservative repair price. At expiry or later, or below the required deposit,
`stale_or_short` derives rejection and restoration of the entire projected
position and token state. The restored position has the same clock readbacks
at the same market cut. A failed transfer or a failed enclosing suffix,
including a later target check, also restores the entry state. Sponsored
rollback starts after report acceptance and earlier committed items.

## Applying the theorem

The projection starts at a distressed live position with authenticated owner,
ledger, index, and price observations. The owner and custody addresses are
distinct and the effective observation epoch is bounded by the current one.
The successful case assumes the ledger reaches the token call and that its
logger and enclosing call return successfully. The ledger model projects
positions and the token model projects balances, allowances and supply.

`Binding` requires the addressed clone and genesis registry to select the
same profile token. It ties the token, universe and Augur runtime digests,
token-to-universe and logger links, and the universe's registered token to
that profile. Applying these reads to a transaction requires authentic
same-cut observations. The fixtures instantiate the reads symbolically.
The profile records and constructor arguments establish configuration.
The evidence for specific historical runtime reads is described in the
[parent proof](../README.md#genesis-rep-transfer-evidence).
Other constructor-supplied tokens require their own movement semantics.

## Replay

From the repository root with native Lean 4.36.0 and solc 0.8.35:

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc \
  bash formal/solidcore/inv64/ConfiguredRescue/replay.sh
```

For offline use, add `--records DIRECTORY` with the five pinned Blockscout
responses in the [funding replay format](../../inv49/GenesisFunding/README.md#focused-replay).
The runner checks both current deployment manifests and record digests,
reuses the funding proof's compiler bindings and build, and checks the exact
axiom sets. At the merged baseline `03e14b8df6`, the runner compiles the current Solidity tree and compares the resulting rescue arithmetic with the inherited proof input. It checks both updated factory addresses and their constructor bindings. The ledger differs from the inherited rescue
binder's archived source only by deletion of an unused import. Both fixtures
deposit 19 from 30, raise indexed principal from 81 to 100 and check the
maximum allowance decrement and the untouched wallet holding 50 REP.
