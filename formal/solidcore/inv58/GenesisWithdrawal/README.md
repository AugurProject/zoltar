# INV-58 withdrawal with repository Genesis REP

This slice extends the opening-read withdrawal model at
`2241065fafd28c0d0d8f3fb701366a031be5d5fb`. It covers a shared pool report
escrow with repository WETH9 collateral and either a Zoltar-created child REP
or the repository's `GenesisReputationToken`. `ofChild` accepts the existing
OpeningReads installation, including its committed child supply history.

One opening boundary supplies the escrow and oracle identities, the feed
clone and implementation, the pool and factory bindings, the configured
universe and token address, and the keyed holder, balance, and supply reads.
For genesis, the universe key is zero and the code at the configured address
must match the compiled repository runtime with the constructor's immutable
theoretical supply inserted. The opening supply read must agree with that
word. An externally configured genesis token can satisfy the registry and
clone bindings with different code. The exact runtime requirement excludes
that configuration from the Genesis REP conclusions.

`transfer_writes` gives the literal source debit and live destination credit
for all three installed token cases. The inherited ERC20 credit is modular
and the WETH9 credit is checked. A funded, successful self-transfer preserves
the balance because the credit reads the debited slot. Public transfer
preserves allowances and total supply. The two withdrawal callers skip zero
amounts. The oracle executes its release first, and the escrow reads its
residual balance after that call.

`single_delivery` proves authorization, the sponsor-only redirect, and
`Accounting` from the common opening state, including the holder sentinel,
cleared escrow balance, recipient delivery, and the frame that preserves the
idle token. It separately gives the oracle balance. `batch_delivery` gives
the same endpoint balances and selected holder slots for both tokens relative
to the opening, including when the sponsor is the oracle. Its frame preserves
all unrelated holder slots and token balances. Failure restores the opening
projection. After a failed batch, any caller can independently deliver a
selected leg to the sponsor if that leg succeeds from the restored state.
The single-leg frame preserves the other claim.

## Replay

Run from the checkout with native Lean 4.36.0, native solc 0.8.35, and the
repository's Bun dependencies.

```sh
python3 -B formal/solidcore/inv58/GenesisWithdrawal/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay pins the imported models and source binders, checks the withdrawal
call order and installation edges, resolves the inherited public REP
transfer and its storage writes, checks WETH9's public transfer, and generates
the Genesis runtime template from the repository compiler settings and the
immutable reference table. It compiles the necessary imported modules only
and audits the new proof and examples for axioms. The Genesis example uses a
100-unit supply split across the oracle and escrow. It exercises a successful
batch with an escrow residual, a sponsor redirect to the oracle, and a
failed Genesis leg after WETH9 succeeds followed by independent WETH9 delivery.

## Remaining premises

The source projection assumes authentic and coherent same-step observations,
including the attested oracle, escrow, feed implementation and child REP
images with their immutables substituted. The child budget follows from the
existing committed history. The Genesis evidence takes an opening supply
coverage bound for the distinct participating addresses. The runtime
template and matching supply read alone do not prove that coverage or certify
the history of the opening balances. The proof consumes the bound at entry
and derives the bound for the second transfer from the first transfer's
writes. The example is a satisfiable modeled opening with fixture images for
the other contracts. Deployment attestation and reachability of the
aggregate credit through earlier reports, disputes, and settlement remain
premises.

The projection uses ordinary token call semantics and sufficient gas,
standard return decoding, and atomic EVM rollback. It leaves out opcode
execution, logs, inclusion, enclosing-frame commit or rollback, and accounts
outside the modeled storage. Delivery is conditional on the public guards and
token transfers succeeding.
