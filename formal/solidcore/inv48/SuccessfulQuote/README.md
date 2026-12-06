# INV-48 successful quotes and initial REP funding

This package targets published revision `6bfeb5523c`. The price getter and both
funding routes are modeled as symbolic executions with explicit normal return
and revert. `none` is the projection of revert. Prices, configuration fields,
and successful minimum reads are uint256 words. Failed reads, including failure
of the checked collateral-minimum addition, are represented by `none`.

- `getter_iff` characterizes normal return in terms of the two successful
  reads, positive price, valid uncertainty, positive liquidation floor, and
  representable rounded REP-side bound. `getter_reverts` covers the negation
  of each literal catalogue condition. `Inv32Rounding.rounded_correct`
  supplies the full-precision floor and checked ceiling increment, including
  overflow in either operation.
- `getter_least` gives the returned word's fit and the equivalence between
  being at least that word and satisfying both collateral inequalities.
  Instantiating the equivalence at the returned word gives its eligibility.
  `getter_monotone` compares two normal returns with the same reads and
  uncertainty.
- `request_funds` applies to both public routes. The getter guards the
  original supplied collateral and the request separately rounds its REP
  conversion. `request_link` recovers the successful escrow creation,
  collateral pull, and REP transfer from that same request. The event names
  the universe-bound token, sponsor, created escrow, and exact rounded amount,
  which covers the observed REP minimum and fits uint128. The sponsor's
  post-transfer balance plus that amount equals its pre-transfer balance.
  The escrow's post-transfer balance equals its pre-transfer balance plus
  the same amount, with the sum representable as a uint256.

## Source correspondence

The published `CurrentFunding` compiler-AST binder checks the exact
Solidity sources at the pinned revision. It resolves both public routes to
the shared request, checks the quote assignments and helper operands, follows
the universe-bound token in factory construction, resolves the canonical
`ERC20.transferFrom` declaration, and supplies the price precisions.

The helper takes the sponsor from `msg.sender` and creates the recipient
with `new SharedPoolReportEscrow`. At CREATE, an account with nonzero
nonce or nonempty code triggers the EVM collision rule. In the canonical
execution the sponsor is the transaction sender, an executing contract
account, or a contract executing its constructor. The transaction sender
has an incremented nonce, contract accounts have code or a nonzero nonce,
and a creating account has its nonce initialized before initialization
code runs. `created_distinct` combines this occupancy fact at the creation
cut with the successful creation of the address used by the transfer.
Preexisting REP at the recipient is allowed because token balances live
in the REP contract's storage.

`ledger_conservation` inducts from the empty ERC20 ledger over committed
mint, burn, and transfer updates. It models the checked supply increase,
balance checks, unchecked word writes, and the ordered debit and credit,
including when a prior transfer aliased. The induction reuses the published
INV-39 finite balance lemmas to derive equality of the balance sum and
circulating supply and prove the sum fits a word. For the two distinct
accounts, `checkpoint_pair_fits` derives the word bound from that history.
The transfer's balance guard then bounds the credit at this same call.

## Residual deployment premises

- The Lean result is a symbolic source projection. Applying it to a
  deployment requires matching the actual getter reads and request cuts,
  the authenticated sender and nonce/code observations at CREATE, the
  constructor result and collateral pull, and the completed suffix to
  the modeled invocation. The projection of creation supplies all other
  CREATE and constructor behavior.
- The deployed universe entry must resolve to the token whose actual
  pre-REP-call balance slots are represented by the reachable ledger.
  The snapshot is after creation and the collateral pull. Its allowance
  is for the sponsor and feed as spender. The concrete token's return,
  event, and slot writes must project to the same inherited ERC20 call.
  The balance history models canonical child REP and the repository's
  canonical testnet genesis token. An independently supplied external
  genesis token requires evidence of the same ledger and transfer
  semantics. The universe registration checks alone establish neither.
- The exact balances describe the initial transfer checkpoint. Later
  escrow, oracle, and sponsor-callback actions can change custody.
  Replay does not check a refinement from arbitrary raw public ABI or
  bytecode traces to these projections.
- The historical finding about raw price 1 and positive uncertainty
  remains applicable. Issue #1869 preserves the earlier wording.

## Replay

Run with Lean 4.36.0, native solc 0.8.35, and `LEAN_PATH` pointing to the
built Lean dependencies of the pinned DarkFlorist/solidity-lean checkout. Supply the checked
`TwoWayConstantProductMathHarness.lean` model used as `Inv32Generated`
by the published INV-32 replay. The model digest is checked and the package
builds its project-source closure in a temporary directory, including the
published INV-39 balance lemmas. Audit checks the shared funding theorem
and elaborates its specialization to each public route.

```bash
python3 formal/solidcore/inv48/SuccessfulQuote/replay.py \
  --inv32-model /path/to/TwoWayConstantProductMathHarness.lean
```

Set `LEAN` and `SOLC_035` to override the executables. `axioms.json` is the
reviewed Lean 4.28 report. There, the inherited INV-32 bit-vector proofs
appear as the two compiler trust axioms. Lean 4.36 instead records each
`bv_decide` or `native_decide` use as its own generated axiom. The replay
audits every such certificate individually; it does not allowlist name
patterns. Each certificate must:

- be a closed `e = true` axiom generated for its owner declaration;
- be used by that owner;
- have its owner in the rebuilt pinned `Inv32ExecutionBridge` module.

Each theorem's standard axioms must equal its 4.28 set without the two trust
axioms. A theorem has certificates exactly when its 4.28 report used native
evaluation. `sorryAx` and any other axiom fail the replay. The full report,
including each certificate's goal hash, must equal the reviewed
`axioms-4.36.json`. Use `--record-axioms PATH` to write an observed report for
review. That mode always exits with failure.
