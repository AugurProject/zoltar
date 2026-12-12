# INV-16 committed prepare history

> **Historical on main `4e35331bcc`.** This runner is not ported: its `sources.sha256` pins the pre-port INV-16 checker files and the old coordinator, `SecurityPool.sol` and Zoltar sources, and its history model uses the old `_prepare` store order and the root field at byte 23. On main the root field is at byte 22 and `_prepare` (`SecurityPoolForkCoordinator.sol:268-288`) has a different setup prefix. The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

Baseline `48b0f00acc`. This package proves the literal readback clauses of
INV-16 for the projected committed history in `Inv16PrepareHistory.lean`.

## From the call to the readback

The coordinator obtains its child key before testing `prepared`.
`reuse_returns` models the early return using the actual packed flag and
the full raw outcome argument. It returns the existing child and leaves the
call's storage and lineage unchanged. The enclosing transaction may still
do other work.

For a fresh prepare, `FreshCut` describes the storage and observations
after `SecurityPool.prepareForkChild` returns and the child metadata is
written. Its caller, configured Zoltar, transaction and call position
identify the same occurrence. The replay reuses the typed child-key and
guard selection from CoordinatorStorage and checks the Zoltar mapping and
packed coordinator fields with native solc. `FreshCut.native_resolution`
connects the selected key to its post-setup native parent, outcome and
nonzero token. The fork question is the second field of the *parent's*
universe reply. The child's own fork-question field may change when it
forks. `FreshCut.operands` connects the root operand to bits 184–247 of the
coordinator's observed parent word at this cut.

The physical getter chooses the tail in `tail_sound`. A hit assigns the
parent root. A miss runs the committed FirstFixExecution checker and uses
SetterTrace's ordered-write certificate to derive the new map and child
root. Row widths are induced from the blank store. Fresh rows acquire
width bounds from the certificate, and rows outside the allocation interval
retain their previous bounds. Equating every abstract row with a physical
decode would be too strong because the latter truncates arbitrary Nat row
IDs to uint64.

`committed_sound` starts with the empty map and the configured origin
root. It carries the representation, counters and every prepared
lineage through surrounding writes, fresh prepares, and prepared reuse.
`first_read` gives the encoded word and decoded public result for all
queries on a represented branch. `preserves_first` proves that appending
any later proposals leaves the earliest outcome in force. Invalid is word
1 with public result `(true, 0)`. Absence is word 0 with result
`(false, 0)`. `retained_read` preserves the old observations after another
branch is installed, and `siblings` distinguishes first-fix outcomes on
two siblings in the same store.

## Boundary of the result

- Dispatch, cut order and enclosing commit are observations supplied by the
  history projection. The frame before the tail includes the ordinary
  setup writes, and the frame after it includes the rest of the successful
  outer transition. Reverted attempts contribute no committed tail by
  atomic rollback. A successful inner return by itself establishes only
  that the tail was reached.
- The Zoltar account and reads must be authenticated. The current source
  uses the same child function in the coordinator and pool. Native
  deployment installs parent, outcome and token at that key. The pool can
  also reuse a native token installed before this call, so the cut requires
  both the requested parent and the raw outcome to match the retained record.
  INV-11's installation provenance gives a same-parent receipt on its checked
  reuse domain. That evidence alone does not establish exact
  outcome identity under a key collision. A complete canonical trace still
  needs receipt or equivalent installation provenance, including this
  identity on native reuse. The prepared coordinator shortcut does not
  repeat native resolution.
- The map, assignment, and retained-root premises are physical frame
  conditions. The setter certificate compares wrapping write addresses
  with represented words. The child assignment must be separate from
  map observations, and a retained branch's root slot must be separate
  from the assignment and all setter writes. `frame_of_words` reduces
  surrounding-write framing to the counters, index and allocated row
  addresses and packed root fields. Unrelated accounts have separate
  storage. Within one account, the remaining alias checks are obligations
  on the concrete addresses. The all-query theorem consumes a frame on
  every index field, which a finite query fixture alone cannot establish.
  At setup the coordinator writes the child clock, branch parent, branch
  outcome and prepared byte. The prepared byte shares the child root word,
  so this write requires a packed field frame. Calls to the pool and Zoltar
  have separate account storage. The freeze and the caller's continuation
  can also write coordinator clocks, forks, choices, branch metadata and
  the reentrancy flag. Their frames must hold through all intervening
  writes to the coordinator account.
- A zero-guard invocation must supply a successful checked execution.
  This proof derives the representation and lineage from initialization
  and removes the full raw-row prestate equality premise. It still needs
  extraction of the complete committed projection, canonical provenance,
  the execution-to-checker bridge, and the stated storage frames to cover
  all actual executions. The result is a source-level simulation of
  certified histories.

## Focused replay

Use Lean 4.36.0 and native solc 0.8.35 with the existing checked SolidCore
and EvmYul import directories.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc \
INV16_SHARED_IMPORTS=/path/to/solidcore/lib/lean:/path/to/evmyul/lib/lean \
sh formal/solidcore/inv16/PrepareHistory/check.sh
```

The driver validates baseline input hashes and compiler layouts, rebuilds
the local dependencies, checks theorem axioms, and evaluates the existing
first-fix fixtures and the new multiple-level history fixture. The new
fixture writes different sibling outcomes, enters a branch with additional
questions, hits an inherited Invalid despite a later conflicting proposal,
and takes the prepared shortcut. It checks retained reads and the unchanged
root and node counter on the inherited path.
