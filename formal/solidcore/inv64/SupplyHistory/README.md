# Child REP supply bounds for rescue and withdrawal

`ordinaryRescue_success` discharges both canonical rescue token bounds with
one committed child history. The rescue binding identifies the clone's universe
and REP address. Its selected token state must agree with the checkpoint's
deployed `balanceOf` and `totalSupply` observations. The theorem preserves the
canonical rescue conclusions for the position, token balances, circulation and
allowances.

`Withdrawal.Opening.checkpoint` supplies the INV58 REP budget from the same
balance theorem. For a third distinct recipient it counts all three balances.
For an oracle recipient it counts the oracle balance once. The installation
rules out oracle/escrow aliasing, and the budget applies to recipients outside
the escrow. The opening exposes the installed factory, universe and REP
binding, the observed holder slots, and the token-indexed balances.
`Withdrawal.single_eq` and `Withdrawal.rep_withdrawal_success` apply the
derived checkpoint to canonical dispatch and successful REP accounting.

The shared theorem removes each counted address from the finite balance list
before bounding the remaining balances. It uses
`Inv39.FactoryHistory.validAtPrefix` on an arbitrary published history from
the vacant registry slice. `Inv39.Current.Token.valid` equates the balance
total to circulation and bounds circulation by the current theoretical
supply, which fits a uint256. There is no assumption about the mint tally,
transfer route, positive supply, or how much the selected addresses hold.

## Residual premises

- The committed deployment and token calls must project to a published
  INV39 factory history for the selected Zoltar address, universe key and
  CREATE2 result. The INV39 source projection retains EVM caller authentication,
  creation freshness, storage key separation and rollback premises.
- The deployed reader results and consumer inputs must refer to the same token
  and storage checkpoint. Replay checks that the child inherits the ERC20
  readers returning the balance mapping entry and circulating supply slot.
  The equality between real observations and the history projection is still
  an input. Replay supplies no RPC capture or bytecode refinement.
- Rescue retains the canonical direct ordinary route premises, including the
  live owner and epoch, distinct sender and ledger, and successful transition
  at the bound accounting checkpoint. An application at transaction entry
  still needs the canonical prefix correspondence and preservation of the
  relevant REP balances and allowances up to that checkpoint.
- Withdrawal retains the canonical deployed feed, oracle and escrow
  installation and its holder-word and other-token word premises. The
  non-REP transfer behavior stays within the canonical WETH model. Success
  claims require a successful canonical execution, including its authorization
  and funding conditions.

## Scoped replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv64/SupplyHistory/replay.sh
```

Replay extracts the dependencies from Git commit `a0614805c3`, checks the
scoped Solidity bindings, and compiles the necessary Lean modules in a
temporary directory. The fixtures reuse one token history after a mint,
two transfers and a burn. They apply the public theorems to a finite-allowance
rescue and to REP withdrawal with a distinct recipient and an oracle recipient.
The audit checks the transitive axioms of the public proof roots and fixtures.
