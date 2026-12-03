# INV-58 independent withdrawal rights

At revision `dd318d11d20ccd065e0eaa6cbf517293e10a4b02`, anyone can select
either supported asset for delivery to the sponsor. A different recipient
requires the sponsor as caller. The single-token selector checks the
recipient, asset and sender before invoking the helper. The oracle sees the
escrow as its immediate caller and debits its holder slot for that asset.
The oracle sends directly to the chosen recipient, then the escrow reads
its own balance of the same asset and forwards the residual there.

`public_rights` establishes this selection and authorization rule with
arbitrary behavior of the helper. It conditions on the sponsor being
distinct from the escrow and keeps the helper's environment fixed when
comparing callers. The single selector has no call to the other asset.

`single_iff` characterizes actual success in the two-transfer accounting
model. It requires the public authorization guard, a nonzero destination,
enough funds and room for each required credit, an accepted result for
each nonzero send, and a successful escrow balance read. The second send
uses the post-oracle balance. A zero send needs no token acceptance. The
criterion mentions only the selected token and its execution responses.
`native_available` specializes it to the installed repository REP and WETH
pair. The published installation and word-budget premises apply.

`profile_rights` proves that every successful single withdrawal in the
mainnet WETH/REP projections enforces the recipient restriction and preserves
the other asset's entire balance map and the escrow's oracle claim for it.
`profile_retry` starts with a failed two-asset batch and permits a fresh
authorized caller and destination. Atomic rollback restores the original
accounts even after a completed first leg. If the selected asset meets its
delivery conditions, the theorem constructs a successful individual return
and proves its accounting, including the other claim. It never assumes the
selected call already returned successfully. The accounting treats a transfer
to the oracle itself as a self-transfer, counts the escrow residual separately,
and retains the OpenOracle sentinel when the original slot was nonzero.

The mainnet profiles share WETH at
`0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2`. Replay checks its verified
Solidity 0.4.19 source and runtime digests. Both sends use direct transfer
and skip allowance spending. The proof models its modulo credit explicitly.
The two configured Augur REPv2 child tokens use checked balance writes and
invoke the bound Augur logger. Replay checks both manifests and the five
pinned token, universe and logger records. The repository WETH source is
checked separately with its own compiler and storage binding.

## Scope

The transaction must address the installed escrow and oracle, with their
actual distinct asset addresses, immutable sponsor and token identities.
The opening words, balance reads, call outcomes and token implementations
must describe the same call frame. Report release means a withdrawable
credit in the escrow's aggregate oracle slot. The proof begins at the
withdrawal boundary. The rollback statement compares the state at the
failed invocation and the next invocation with no intervening changes.

A source-level selection right extends to any configured asset. Interpreting
a successful call as exact economic delivery or proving a third-party
balance frame for arbitrary token code requires truthful reads and the
corresponding transfer and callback behavior. A generic pool may select
collateral other than WETH. Gas or a selected token failure can prevent
delivery. The source and runtime records bind implementations, while the
installed runtime and live call context are deployment premises. No
whole-protocol bytecode refinement or transaction-specific state attestation
is supplied here.

## Replay

```sh
python3 -IB formal/solidcore/inv58/IndependentRetry/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

The runner checks the literal catalogue clause, compiler-resolved escrow and
oracle calls, storage layout, installation and WETH bindings, then compiles
the imported and local Lean modules. It checks every local theorem's exact
axiom inventory. For offline replay, pass `--records /path/to/records` with
the five files used by ConfiguredWithdrawal and the WETH verification record
named `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2.source`.
