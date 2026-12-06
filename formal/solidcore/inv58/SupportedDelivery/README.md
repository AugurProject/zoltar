# INV-58 withdrawal rights for supported tokens

For a released claim on a supported token, `ordinary_rights` proves that every caller can deliver to the sponsor and that a successful redirect requires the sponsor as caller. `ordinary_retry` starts with a failed withdrawal frame and constructs a successful, authorized single-token delivery from the restored state. The unwithdrawn token retains its entire balance map and its holder slot at the oracle. The theorem makes no transfer or balance-read assumption about the idle token. [Public adapter proof](Adapter.lean) · [Catalogue](../../../../docs/reference/invariants.html#inv-58)

The public selector checks the configured token, caller and recipient. The oracle then debits the withdrawing escrow's selected holder slot, retaining its virtual one-unit sentinel. It sends the released amount to the recipient. The escrow reads its actual remaining balance and sends that amount to the same recipient. A zero send is skipped. When the sponsor redirects to the oracle itself, the first send is a self-transfer and the second credits the escrow residual. The proof derives the necessary recipient headroom from a finite ownership ledger for the selected token with total units fitting a uint256. It does not assume either transfer has already succeeded. [Withdrawal accounting](Delivery.lean)

## Funding a released claim

For each ERC-20 independently, the accounting history tracks raw oracle custody, withdrawable holder amounts above sentinels, and stakes still locked in open games. Induction proves that custody covers the sum of open stakes and withdrawable amounts. A matching closing escrow slot is therefore funded.

- Report creation funds the stake. Settlement removes that stake and credits the current reporter.
- A dispute replaces the old stake with the new one. On the non-swapped side it collects or releases the difference. On the swapped side a replacement reporter funds the old stake, the new stake and applicable fees while the old reporter receives twice the old stake plus its fee. A self-dispute collects or credits the net change. The accounting allows an omitted protocol-fee recipient and the reduction in withdrawable credit if a direct increment encounters an uninitialized sentinel.
- Internal credit used for funding reduces the external amount pulled. Deposits, including a completed Permit2 deposit, add equal custody and withdrawable credit. Internal transfers, sentinel initialization, and a failed push followed by internal credit leave aggregate value unchanged. An external withdrawal reduces the claim and custody, with a possible self-transfer retaining the cash. Token donations can increase custody.
- For an ordinary externally funded report starting with no withdrawable escrow slot, `first_settlement` also derives funding directly from its first settlement's custody and holder writes. `first_dispute_credit` does the same for the old reporter's swapped-token credit at its first externally funded replacement. The oracle can have arbitrary prior cash.

[Custody and credit proof](Custody.lean) · [OpenOracle](../../../../solidity/contracts/statoblast/openOracle/OpenOracle.sol)

## Correspondence premises

A21 and A22 supply the intended transfer and recipient model. `Ordinary` states the exact boundary used by the proof. The selected asset returns its actual balance. A funded transfer to the compatible recipient with room for the credit completes through the applicable safe wrapper and changes only the two transfer balances. The transaction has the gas for those calls. The token must have consistent finite ownership with issuance fitting a word. This is a token-accounting or deployment premise for generic collateral. [Asset model](../../../../docs/reference/security-model.html#assumption-a21) · [Recipient model](../../../../docs/reference/security-model.html#assumption-a22)

A23 supplies verified deployment selection. The holder words, oracle custody, balance ledger, sponsor, assets and escrow must refer to the same installed contracts and operation boundary. The report's successful creation requires distinct assets. Delivery to the sponsor uses its ordinary nonzero address distinct from its freshly created escrow. The oracle also differs from that escrow. The retry compares a failed call and a separate selection on its restored state under A26 rollback, with no intervening change. [Deployment assumption](../../../../docs/reference/security-model.html#assumption-a23) · [Execution assumption](../../../../docs/reference/security-model.html#assumption-a26)

The aggregate model is a source-level projection. Applying it to a whole chain history requires matching the actual funded pulls, holder changes and active stakes to its steps, including internally funded disputes, nested committed operations, external transfers and any preceding unrelated reports. Its closing free total is the sum of the actual oracle holder words after removing sentinels, and closing cash is the selected token's actual oracle balance. The replay checks the source bodies and holder-writer inventory. It does not mechanically construct a projection from an arbitrary EVM storage history. The availability proof starts at a valid released credit and does not guarantee settlement, transaction inclusion, or delivery of an incompatible asset.

## Replay

From the repository root with native Lean 4.36.0 and solc 0.8.35, run

```sh
python3 -IB formal/solidcore/inv58/SupportedDelivery/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The runner pins the literal clause, security model, source and dependencies to `019f9fc495`, compiles the escrow and oracle, checks the report funding and holder writers, rebuilds the imported Lean modules, and audits the twelve local theorem reports.
