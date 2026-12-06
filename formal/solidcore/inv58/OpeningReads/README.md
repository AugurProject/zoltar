# INV-58 withdrawal opening reads

`OpeningReads.lean` proves delivery and rollback for an installed shared pool
report escrow using a Zoltar-deployed child REP and the repository's WETH9.
The public entry model takes the escrow receiver and the call arguments.
It computes the opening accounts from a single `Reads` observation indexed by
a withdrawal boundary (chain, block hash, transaction index, and step).

- The receiver selects the escrow's sponsor, feed, oracle and supported tokens.
  The creating feed selects its pool and its clone suffix supplies the universe
  and REP. The factory's Zoltar binding, child token registry, feed registry and
  pool collateral observation must agree at those keys.
- `InstalledAt` uses the INV-59 clone runtime encoding and exact compiled WETH9
  runtime. It requires the escrow, OpenOracle, child REP and feed implementation
  byte observations to match attested reference images. Its SupplyHistory
  witness links the history's Zoltar address, universe, registered token,
  balances and supply to the same observations. It derives the REP balance
  budget used by CanonicalWithdrawal, including when the recipient is the oracle.
- `opening_inputs` gives the release from
  `tokenHolder[oracle][escrow][token]` and the opening residual from
  `balanceOf[token][escrow]`. The withdrawal model executes the oracle release
  first and reads the escrow balance for the residual transfer afterward.
  `authorized_from_reads` exposes the public guard, including the sponsor-only
  redirect and the exclusion of the escrow itself as recipient.
- `single_delivery` proves the selected holder sentinel, cleared escrow
  balance, exact recipient and oracle balances, and preservation of the idle
  token. With an oracle recipient, the oracle's self-transfer leaves its
  balance unchanged until it receives the residual. `batch_delivery` proves
  both deliveries relative to the same opening accounts. A failed public
  entry restores those accounts, including an earlier successful WETH leg of
  a batch. `independent_delivery` gives permissionless delivery to the sponsor
  when that leg can succeed from the restored state, with the other claim
  preserved.

`Examples.lean` applies these theorems to a child REP history with transfers
and a burn. It demonstrates a sponsor redirect to the oracle, a successful
batch, single rollback, and a batch that fails on REP after WETH succeeds.
The last example delivers WETH independently to the sponsor from the restored
state.

## Replay

Run from the checkout with native Lean 4.36.0 and native solc 0.8.35.
The WETH9 runtime check uses the repository's Bun compiler setup.

```sh
python3 -B formal/solidcore/inv58/OpeningReads/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35
```

The replay pins the reviewed inputs at `54f79323fc4810b9b24a6d0e1508f96904d53623`.
It binds the withdrawal guard and call order, the nested oracle holder map,
the token balance and supply readers, the escrow and feed installation edges
and the child REP history catalogue. It compiles the necessary dependencies
and the new slice in a temporary directory, then audits the new public
theorems and examples for axioms.

## Residuals

Applying this source projection to a live call requires authentic same-step
observations of the call context, installed code, immutables, registry and
storage values, plus a committed child history ending in the observed REP
state. The replay checks source bindings and WETH9's compiled runtime. The
other instantiated reference images and their immutable substitutions are
deployment evidence. The proof starts with the observed aggregate oracle
credit and residual balance, whose provenance may include earlier reports,
disputes, settlement, or other activity.

The transfer correspondence covers the canonical child REP and WETH9 pair.
For any other configured token, including an externally supplied genesis REP,
application of the underlying Withdrawal accounting theorem requires a
truthful balance read, exact accepted transfer effects, and a write frame
preserving unrelated holder slots and token balances, including effects of
nested calls. A batch requires these conditions for both legs.

The execution proof is a Lean source model of the public withdrawal paths.
It takes call context, token dispatch, sufficient gas on the modeled path,
and atomic EVM rollback as semantic premises. It leaves out opcode execution,
deployment attestation, event logs, transaction inclusion, enclosing-frame
commit or rollback, and effects outside the projected accounts. Successful
delivery remains conditional on authorization and the modeled transfers
succeeding.
