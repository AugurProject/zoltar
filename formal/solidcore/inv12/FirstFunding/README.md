# INV-12 first committed funding

`FirstFunding.lean` starts with construction of one coordinator and the default
row at `forks[source]`. Its history includes source freezes, successful choose
updates at child keys, prepares, branch starts, failed attempts, and recovery calls. A recovery's
identity includes the source, block time, question, owner, and share amount.

`firstness` characterizes a clear funding flag by the absence of an earlier
committed source recovery. The deadline check runs after inline freeze and before
funding. An attempt that reverts anywhere rolls back the projected state,
including any inline freeze and funding stores. On the first committed recovery,
`first_write` derives the flag and subtraction from the row immediately after
the inline freeze. The flag changes the packed word by 256, preserving both the
frozen byte and the migration-prepared byte. `later_recovery` skips the funding
arm and `funded_suffix` carries the original amount across intervening attempts.
`staged_start` gives one commit decision to the child preparation and the source
migration byte, including any inline freeze. `recovery_preserves_migration`
carries that byte through both successful and reverted recovery calls.

`journal_first_funding` uses the events and block times projected from those
same updates, with the same source, child key function and requested child.
Calls preceding the first committed freeze match `beforeFreeze`. Starting
with the call that commits the freeze, each prefix event and block time
matches a Journal entry. The first freeze timestamp must match the Journal
cut, including when the terminal recovery freezes inline and the Journal
has no post-freeze prefix entries. The terminal argument is the committed
call at the Journal funding timestamp. The preceding
row's assigned cash and the selected child's counters match
`Journal.first_funding_frame`. The neutral word matches
`Journal.funding_amount` and the Journal's initial neutral basket.

## Execution premises

This is a source-level projection with a compiled transaction replay. Applying
the Lean result to another execution requires these observations at its concrete
call boundaries.

- The history starts at deployment and includes every call that can write the
  selected row or the tracked child and assigned-cash slots, in execution order.
  Map addresses and child keys identify those same physical rows throughout.
  The Journal's key-separation premise governs the selected domain. A frame
  call leaves the tracked fields unchanged.
- The prefix observation covers entry and lock checks, source readiness and
  successful setup calls, and their argument/return decoding. Native fork time
  and deadline are those of the selected source. For each participating source,
  the first committed freeze returns the cash and commitment from its Journal
  seal, including when that freeze occurs inside choose or recover.
- A successful choice uses the observed child key and owner export, reads the
  preceding branch counters, and finishes the checked additions, subtraction,
  mulDiv and child import. It excludes the duplicate-owner path. The shared
  ChildSlots update is the exact counter and assigned-cash projection on these
  checked operands. A standalone migration observation denotes the source
  migration operation. A successful start stages the child preparation and
  source migration together. Its setup and tail observations cover the
  actual child row, branch deadline and completion of the start path. A
  repeated start leaves the projected state unchanged when its child and
  source migration are already prepared. Auxiliary call effects, including
  external calls, preserve tracked fields except for the indicated coordinator
  updates.
- For `finalizeBranch(child)`, `finalizeAttempt` reads the installed branch
  at that child. An unprepared child reverts. On a prepared, unstarted
  branch, `_finalize → _start → _prepareSourceMigration` can set the
  migration byte of the stored parent. The parent is already frozen, so
  this write preserves its freeze time. Ready and previously started
  branches frame the tracked words. Supply the actual branch flags here.
- For `ensureReady(child)`, the origin path frames these fields and the
  prepared path uses that same finalizer. On the other path, supply the
  outcome and parent from `zoltar.universes(child)` and the token read at
  the same key. `ensureAttempt` checks token presence and the recomputed
  key and projects freeze, preparation and start under one decision.
  On both entries the decision includes the recapitalization deadline,
  downstream activation, final readiness where required, and outer commit.
- The recovery attempt uses the actual public arguments and records whether the
  prefix reaches the local checks. The model checks the timestamp and, when
  unfunded, the subtraction bound. A committed result requires successful
  conditional withdrawal, question read and rights check, complete-set
  consumption, recording, payout, and modifier exit, with no ancestor revert.
  These operations may change recovery counters and balances. For this
  projection they frame the funding, choice and freeze fields. The Lean model
  does not verify the external responders or refine arbitrary bytecode traces.
- The Journal's inventory and coverage premises still apply. The model uses
  natural numbers on successful checked Solidity operations. The packed word
  represents the three canonical Boolean bytes in the fresh mapping row.

## Focused replay

Run from the repository root with Lean 4.36.0, solc 0.8.35, the pinned SolidCore
build used by Journal, and Anvil.

```sh
python3 -B formal/solidcore/inv12/FirstFunding/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 --solidcore /tmp/i50-final-apply \
  --anvil /path/to/anvil
```

The driver checks the coordinator's Solidity input set and Journal against
`9bcb2702de`, reuses the audited Choices import closure, checks solc's field
layout, and rebuilds the published Journal proof dependencies. The import
closure adapts the unrelated OpenOracle pragma in compiler input, leaving source
files unchanged.

The compiled coordinator runs against explicit dependency responses in
`Fixture.sol` on a fresh local chain. Storage reads and depth-one SSTORE traces
check construction, early exclusion after inline freeze, failed share
consumption after the funding stores, a first committed recovery with assigned
cash, a later recovery, and a first committed recovery with inline freeze.
They also check rollback of the withdrawal and the exact selected branch
counters. A fresh `startBranch` stages the child flags and the migration byte
before a forced child-creation revert. The replay checks that both writes
roll back, retries successfully, and checks that recovery preserves the
migration byte. The Lean examples prove the analogous start history, reject a
retimed choice with otherwise identical events and freeze time, and compose
with Journal for both an earlier freeze and an inline terminal freeze.
The axiom audit allows only `propext`, `Classical.choice`, and `Quot.sound`.
