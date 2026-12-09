# INV-19 on main: gross and net proceeds

This runner proves INV-19 against main `4e35331bccf864d51559617cd82986ab517b20bc`. The
parent directory keeps the historical proof for the engine/adapter split at
`6b9947bbfe`. Main merged that split into one clone, `SecurityPoolRepairAuction`, so
the old three-transfer statement no longer describes the code.

## Clause

[Catalogue](../../../../docs/reference/invariants.html#inv-19) at `4e35331bcc`,
verbatim:

> The auction’s gross cash equals filled lots times lot size. Cash delivered to the fork
> coordinator equals the lesser of gross cash and the original shortfall. The difference goes
> to the burn address. Gross cash, delivered cash and burn must reconcile even with a one-unit
> shortfall.

| Sentence | Evidence |
| --- | --- |
| Gross cash equals filled lots times lot size | `proceeds` (first conjunct), bound to `_clear`'s `result.raisedAttoEth = result.filledLots * lotAttoEth`. The Anvil cases check `gross == filled * lotAttoEth`. |
| Delivered cash is the lesser of gross and the original shortfall | `proceeds` (`fork.credit = min g shortfall`). The shortfall is `shortfallAttoEth()`, clone word 5, fixed when the clone is created. |
| The difference goes to the burn address | `proceeds` (`burn.credit = g - shortfall`). The binder fixes the recipient `Constants.BURN_ADDRESS`. |
| Reconciliation, including a one-unit shortfall | `proceeds` (delivered plus burned equals gross, and the clone is debited exactly gross) and `one_unit_proceeds`. The Anvil "one raw unit" and "one raw unit of surplus" cases cover the same edge. |

`empty` covers an unopened auction, an empty book and a cancelled close: a zero gross moves
nothing.

## Source correspondence (main)

All paths are under `solidity/contracts/statoblast/` unless noted.

- `SecurityPoolRepairAuction._clear` (lines 415–428) sets `raisedAttoEth = filledLots * lotAttoEth`.
  Checked multiplication gives `gross`.
- `finalize` (224–258) evaluates `_clear`, stores `clearing` and reads `shortfallAttoEth()`.
  If the raise exceeds the shortfall, it sends the excess to `Constants.BURN_ADDRESS`
  (254) and caps the result. It then sends the result to the fork authority (257). This is
  `split`. Both sends leave the clone, burn first.
- `Collateral.send` (`../Collateral.sol`) returns for a zero amount. Otherwise it requires
  the recipient's balance to rise and the sender's to fall by exactly the amount. That is
  `exactTransfer`.
- `SecurityPoolForkCoordinator._settleBranchRepairAuction` (380–384) takes the returned
  `raisedAttoEth` as the delivered cash. `_initializeChildSettlement` approves that amount
  to settlement, which pulls it into the child book (`SecurityPoolSettlement.createChildUniverse`).
- The clone sends collateral only from `finalize` and `refundBid`. The binder checks this.

`check.py` compiles main's profile with solc 0.8.39 and pins the 80-file import closure. It
checks that each pinned file equals main's blob and that the property text is verbatim. It
then checks the ordered statement anchors above. `test_check.py` rejects five mutations:
the burn amount, the burn recipient, the delivered cap, the shortfall word and the gross
product.

## Changed statements

Compared with the historical `Inv19.lean`:

- `proceeds` drops the engine-to-adapter `receipt` movement, because main has no separate
  engine. The two remaining movements share the clone as sender, in source order (burn,
  then fork authority). The theorem now also proves `burn.debit + fork.debit = g` and
  `burn.senderBefore = fork.senderAfter + g`, where it previously related the receipt to
  the adapter's balance.
- `engineGross` and `adapterSplit` are renamed `gross` and `split`. Their definitions are
  unchanged.
- `one_unit_proceeds` is new. It composes `one_unit` with `proceeds` for the one-unit
  sentence.

## Replay

```sh
python3 -B formal/solidcore/inv19/Current/check.py /path/to/solc-0.8.39 /path/to/lean
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv19/Current/test_check.py
python3 -B formal/solidcore/inv19/Current/test_compiled.py /path/to/solc-0.8.39 /path/to/anvil /path/to/cast
```

`SOLIDCORE` must point to a built DarkFlorist/solidity-lean checkout at `e35dfa4`, for the
`Interpreter` import. `test_compiled.py` deploys `ProceedsHarness.sol`. The harness is a
test-only fork authority, pool, capital ledger and price feed around a real clone of main's
auction. It checks six closes on Anvil.
