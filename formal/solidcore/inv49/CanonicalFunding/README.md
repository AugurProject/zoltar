# INV-49 canonical child REP funding

Baseline `9bcb2702dee5b683ab04250892af9cac414307cd`.

`Inv49.CanonicalFunding.successful` composes FundingHistory with concrete
child REP and reporter storage observations for a successful canonical
`QuestionForker.forkZoltarWithOwnEscalationGame` call. Both the registry
lookup and the reporter point write use the universe from the authenticated
question ledger. INV-39 FactoryHistory gives the selected child receipt,
the validity of the holder balances, and the sum and word bounds needed by
the inherited ERC20 transfer model from INV-64 CanonicalRescue.

- The reporter reads the immutable snapshot for the question, then looks up
  its deadline in the oldest covering checkpoint. A maturity append leaves a
  previous ceiling in place and can only supply the current universe as the
  missing owner. A successful live read therefore supplies the opening
  visible escrow `e` to the shortfall calculation.
- The positive shortfall calls `transferFrom` with the wrapper caller as
  payer and the reporter ledger as both spender and destination. The zero
  shortfall skips the token entry. The concrete step gives the exact payer
  debit, reporter credit and finite or maximum allowance effect.
- The transfer and subsequent reporter approval preserve both supply
  counters. The native threshold is computed again from the approved state's
  theoretical supply and equals the reporter threshold `T`. The allowance
  written for Zoltar at this checkpoint is exactly `T`. The native burn
  and first seal conversion debit only reporter custody, lower both child
  supply counters, and preserve the payer's balance and allowance after
  the pull. A positive remaining conversion overwrites the reporter’s allowance
  to Zoltar with the remaining amount. A zero conversion retains `T`.
- Publishing the trigger allocates a fresh snapshot and changes one
  question pointer. The committed reporter projection has visible
  balance `max(e, T) - T / forkBurnDivisor` at that key, with the haircut
  recorded and all claim inventory preserved. Both the stored question
  and the visible balance are framed at every other key, including the
  same question ID in another universe.

## Execution boundary

The theorem uses the installed canonical modules and their faithful
source-level storage observations. The reporter pointer function represents
`questionMap.get(book.questionRoot, questionId)` at each book's own root.
The source interpretation of a Patricia update is that it replaces the leaf
for the selected question ID and retains the other leaves and roots. The
Lean projection proves the corresponding fresh-snapshot and lookup frame
once the map is viewed through its keys. Each frozen history is the
chronologically ordered view of its persistent forest. The stored key
`tick - 1` is represented by `tick`, and the stored value `owner + 1`
by `owner`. The Lean proof derives the ceiling result for an appended
checkpoint from the ordered view. The Patricia and forest node layouts
and compiler-to-EVM refinement remain outside the checked projection.

The history, registry lookup, holder balances, allowances, reporter
snapshots, append choices, ticks and live inventory refer to the same
successfully executed call. The live inventory is read after seal
maturity and includes the admitted balance changes. The model uses that
observation for the remaining one-for-one conversion. It takes successful
authorization, width and book accounting checks, custody funding for both
burns, storage key separation, and successful wrapper activation as
source-path premises. The activation suffix freezes the canonical
accounting modules. Its repeated reporter seal sees the already sealed
book with all live inventory converted. The proof covers projected REP
and reporter observations through that suffix.

The child-only theorem requires a nonzero registry key. Universe zero
stores a deployer-supplied token and follows a different Zoltar supply and
burn path. Its behavior remains under FundingHistory's external-token
premises. The finite-shortfall example checks the projected interface and
its committed premises. It makes no claim that a child shortfall is
reachable under the full escalation-game economics.

## Replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/CanonicalFunding/replay.sh
```

The driver checks the Solidity tree and catalogue against the baseline,
then runs the scoped solc binders for INV-49 admission, canonical ERC20
dispatch, and INV-39 factory and supply writes. It builds only the needed
Lean modules in temporary storage and checks all new public theorem
reports. The examples apply `successful` with a burn divisor of five to a finite pull, maximum allowance,
and a no-pull overfunded escrow, with neighbor and foreign checkpoint
reads. The audit admits `propext`, `Quot.sound`, and the inherited
`Classical.choice` dependency of the composition.
