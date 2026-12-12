# INV-49 fork admission shortfall

For a successful canonical reporting-triggered fork at main `4e35331bcc`, let
`e > 0` be the triggering question's reporter balance before admission, `T`
the threshold read by admission, and `d` Zoltar's immutable burn divisor.
`Inv49.successfulAdmission` proves that the projected execution:

- issues one REP pull from the payer for `T - e` when `e < T`, with no pull otherwise
- leaves the inventory of winning claims unchanged
- leaves the triggering question with `max(e, T) - floor(T / d)` and its haircut marked paid
- preserves every other visible reporter question balance, including other universe books

## Reproduce

Run from a checkout containing the pinned Git object and its Solidity sources.
Use Python 3.10+, Lean 4.36.0 and native solc 0.8.39+commit.ce47f2c8.
`LEAN` and `SOLC_039` can point to cached executables.

```sh
bash formal/solidcore/inv49/replay.sh
```

The driver verifies Solidity input bytes against the pinned tree, compiles the
import closure without filesystem fallback, checks the ordered admission
statements, and lowers the guard, transfer amount, funded balance and haircut
expressions from the typed AST to Lean. The imported OpenOracle sources use the
main compiler pass's pragma substitution and vendor alias. Scratch files go
outside the checkout and are removed after the theorem and axiom checks.

## Source correspondence

The proof checks a source-bound projection. The storage and call
correspondence below is a manual audit of the pinned code. Lean checks
arithmetic and frames in that projection, without interpreting EVM bytecode
or verifying all reachable states of the underlying storage libraries.

| Source path | Effect on admission |
| --- | --- |
| `QuestionForker.forkZoltarWithOwnEscalationGame` → `SecurityPool.forkWithReporterQuestion` | Resolves the canonical pool through the factory. The pool verifies the registered ledger, native forker and game eligibility. The original caller is forwarded as payer, and the same ledger supplies both key components. |
| `SecurityPoolReporterLedger._liveQuestion`, `_freezeMatured`, `_question` | Requires an existing, unforked, unsealed book and a non-final claim after checkpointing. Maturity can move custody from live to final and append a checkpoint tagged with the current universe. `_question` masks a snapshot's balance only for a foreign finalizing universe. A same-book append preserves the earliest pre-existing checkpoint and can only supply the current universe as a new first checkpoint. The theorem covers both append and no-append cases, in the prologue and the seal. |
| `triggerFork`, `SafeERC20Ops.safeTransferFrom`, `_changeFinality`, `_writeQuestion` | Pulls the computed amount into reporter-ledger custody with the ledger as spender. The top-up adjusts the deadline bucket and live total, then the haircut subtracts from that same question and live total. The only snapshot publication stores a fresh ID under the original key, retains the existing source game and deadline, and sets the haircut flag. |
| `SecurityPoolQuestionMap` and `SecurityPoolPersistentMap` | The key frame uses the point-update contract of the persistent trie. Distinct question IDs have distinct allocated indices. `set` makes a new leaf, preserves the untouched sibling at each reconstructed branch, and keeps any old root and its nodes intact. Publishing the root changes only the triggering book. `SecurityPoolFrozenHistory` supplies the ordered append and earliest-ceiling contract used by the balance projection. |
| Escalation game claim storage | Local winning withdrawals consume existing deposit nodes and carried withdrawals consume existing proofs. Admission calls neither deposit nor carry installation. The custody transfer, question snapshot and migration credit write no deposit node, carried principal, or payer claim. The claim inventory frame captures this absence of a game write. |
| `Zoltar.forkUniverse` and `_burnRep` | With canonical REP behavior, the earlier transfer and approval leave theoretical supply unchanged. The second threshold computation therefore uses the same `T`. Zoltar debits the reporter ledger by `T` and credits the ledger with `T - floor(T / d)` in migration accounting. This credit belongs to the ledger for the universe. |
| `_sealFork`, `Zoltar.addRepToMigrationBalance`, `QuestionLedger.activateForkMode`, coordinator `_freeze` | The seal subtracts prepared credit from aggregate live inventory and converts the remainder one for one, as in `Inv49.seal_credit`. The conversion has no per-question debit. Activation freezes capital and settlement accounting and calls the reporter seal again. The reporter book is already sealed and prepared credit now equals its live balance, so that repeat neither checkpoints nor pulls more REP. |

At the top-up let `x = max(0, T − e)`. The payer is the external caller of
`QuestionForker.forkZoltarWithOwnEscalationGame`. The installed reporter
ledger has no path that calls this entry as payer. For these distinct
accounts, the canonical ERC20 implementation spends the allowance in
`transferFrom` and its `_transfer → _update` subtracts exactly `x` from
the payer and adds exactly `x` to reporter custody. When `x = 0` the
transfer is skipped and both deltas are zero. The reporter ledger itself
calls Zoltar for the fork and subsequent migration, so those later REP
debits use the ledger as source. The payer's net debit for admission is
therefore exactly `x`. For external genesis REP this conclusion uses the
exact-transfer and callback assumptions below. The focused
`ownForkAdmissionShortfall.test.ts` checks the payer's balance before and
after successful admission in both the shortfall and fully funded cases.

The success boundary includes the wrapper suffix and every checked
Solidity operation. Failed calls revert their intermediate writes. The
projection uses natural arithmetic for successful checked uint256 operations.
The subtraction in the shortfall branch is guarded, the divisor is positive,
and the proof also checks the haircut fits in the funded balance. Deployment
uses canonical pool modules. Child REP and the in-tree genesis stand-in use
the repository's ERC20 transfer implementation. External genesis REP is an
interface boundary: the proof assumes exact transfers without callbacks into
the protocol, and transfers and approvals preserve theoretical supply. A
constructor-supplied arbitrary token can violate those assumptions.
