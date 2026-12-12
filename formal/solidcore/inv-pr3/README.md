# Reviewed PR3 migration inputs

Many invariant replays authenticate current proof and driver files by byte equality with a historical Zoltar revision. The move to [DarkFlorist/solidity-lean](https://github.com/DarkFlorist/solidity-lean) `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0 changes some of those files. [`pr3_reviewed.py`](pr3_reviewed.py) lets those replays accept the reviewed migrated bytes without weakening any other equality check.

[`sources.json`](sources.json) lists each migrated file under `formal/solidcore/` with two SHA-256 digests. `historical` is the digest of its bytes at the pre-migration commit `base`. `migrated` is the digest of its reviewed bytes after the migration. The rules are exact and fail closed:

- An unlisted path authenticates only when its current bytes equal its historical bytes. The loader rejects any entry for Solidity sources, `docs/` or a path outside `formal/solidcore/`, so baseline evidence keeps exact equality.
- A listed path authenticates only when its historical bytes have the listed historical digest and its current bytes have the listed migrated digest. Unmigrated bytes are rejected.
- A replay with its own audited comparison, such as the INV-51 documentation revision, passes it as `inner`. That comparison is applied to the pre-migration bytes at `base`.
- `drift` replaces `git diff --name-only REVISION -- PATHSPEC...` and omits only listed paths whose two digests match.
- `build_bytes` and `overlay` give replays that compile or run archived sources the reviewed migrated bytes in place of an archived file whose bytes have the listed historical digest. Archived files at any other revision are left unchanged.

[`lineage.json`](lineage.json) covers proof and driver files that committed branch history changed after a replay's baseline, before the migration base. Each entry bridges one exact older blob, or `null` for a file added after the baseline, to the file's exact bytes at `base`. It records the change kind (`documentation`, `compiler-pin`, `proof-refactor`, `pin-refresh`, `checker-extension` or `added-after-baseline`), the commits between, the baseline revisions that pin the older blob, and a review note. A bridged file authenticates only when its current bytes are the base bytes, or their listed migrated bytes. The loader refuses evidence paths and entries without provenance, and a test checks every digest and commit list against Git.

Shell replays use the same rules through the command line, run from the repository root:

```sh
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py check REVISION PATH...
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py clean REVISION PATHSPEC...
python3 -IB formal/solidcore/inv-pr3/pr3_reviewed.py overlay TREE
```

[`historical.json`](historical.json) covers a proof that a pre-migration refactor changed after replays pinned it, where the refactored file no longer fits those replays' module lists. Each entry names the exact historical blob, the refactor commits, the revisions that pin the blob, and the file's exact base digest. A replay's pin passes the pinned blob and the current file to `historical_source`. When the entry matches, the replay compiles the historical proof, or a separately reviewed port named by its digest in `historical/`, and the current file must still be its exact base bytes or their reviewed migration. Any other bytes fail, and a test checks every digest and commit list against Git.

## Registering the migration

Once the migration's edits are final, run [`register.py`](register.py) from the repository root. It never runs Lean or Lake. It lists a changed file only if one of these holds:

- Its bytes equal the pre-migration bytes after the pin substitutions (Lean 4.28.0 to 4.36.0, the Lean commit and the SolidCore revisions) and a digest map. The map contains the pairs already listed and the `old new` pairs in `--digest-map` files, such as SolidCore source and object digests.
- An `--attest` file lists the exact `sha256  path` of its reviewed bytes. The Lean build owner attests the Lean sources it compiled, and the reviewer attests structural driver edits.

Every other changed file stays unlisted and is reported, so a replay that compares it with a baseline fails.

```sh
python3 -B formal/solidcore/inv-pr3/register.py --attest LEAN_SHA256SUMS --attest DRIVER_SHA256SUMS \
  --digest-map SOLIDCORE_DIGESTS --write
python3 -B -m unittest discover -s formal/solidcore/inv-pr3
```

## Shared compile cache

[`lean_cache.py`](lean_cache.py) lets replays reuse an individual Lean compile from another replay when every input that can affect it is identical. Install its front end as `lean`, before the compiler that serializes Lean processes:

```sh
#!/bin/sh
exec python3 -IB /path/to/formal/solidcore/inv-pr3/lean_cache.py exec -- "$@"
```

`LEAN_CACHE_NEXT` names the compiler it runs on a miss or bypass. `LEAN_CACHE_STORE` names the cache directory, and without it the front end only passes calls through. `LEAN_CACHE_TOOLCHAIN` names the real toolchain prefix. `LEAN_CACHE_LIBRARIES` lists library manifests, separated by `:`. `LEAN_CACHE_SOURCES` lists local olean directories as `OLEAN_ROOT=SOURCE_ROOT`.

A library manifest covers prebuilt immutable libraries, such as SolidCore with Mathlib and its other Lake packages. It records:

- the olean roots in search order, including absent ones
- the digest and stat of every file under each root, including `.olean.server`, `.olean.private` and `.ir` parts
- the native libraries beside each root
- extra files such as `lake-manifest.json`
- each module's direct imports, read from the clean source checkout the sealed manifest names

It is built only from roots that an authenticated sealed manifest names, and each root's tree digest must match:

```sh
python3 -IB formal/solidcore/inv-pr3/lean_cache.py manifest OUT --authenticated-by SEALED.json \
  --root ROOT... --extra lake-manifest.json
```

An import that resolves into a manifest root is keyed by the manifest digest. Library sources may use the module system and any tactics. For each compile, the front end follows the recorded imports from the library modules it imports and checks only the files those modules can load, plus every native library and extra file. A module whose imports could not be read makes it check the whole library. The front end bypasses the cache when any of these hold:

- a checked file's stat differs from the manifest and its content does too
- a reached module gained or lost a file part
- an earlier library root holds another copy of a reached module
- an absent root now exists
- the manifest or the sealed manifest has changed
- the roots appear on `LEAN_PATH` out of order
- another root holds one of the library's modules

The cache key covers:

- the contents of the toolchain's `bin/lean`, `bin/cadical` and `lib/`
- the command line, with the source, root and output paths replaced by placeholders
- the module name and the source bytes
- every `LEAN_*` environment variable except `LEAN_PATH` and the `LEAN_CACHE_*` variables
- the transitive import closure resolved on the current `LEAN_PATH`, with the bytes of each loaded `.olean`, `.olean.server`, `.olean.private` and `.ir` file

An imported module counts only if its olean comes from the toolchain, an authenticated library manifest, a stored compile, or a local source root whose sources pass the checks below. The front end bypasses the cache for any other import, a source that can read files, the environment or processes while elaborating (`#eval`, `run_cmd`, `include_str`, `IO` and similar, outside comments and string literals), module-system sources, a module that shadows the toolchain, and flags it does not model. That includes `--plugin`, `--load-dynlib`, `--run`, `--profile` and Lake's `--setup`. The one `#eval` allowed is the constructor self-check that ends each generated Solidity model, matched exactly apart from its module name and string literals: its value is a `String`, so it runs no IO action, and its output is recorded and replayed.

The front end stores each compile on its own, in a fresh directory renamed into place, as soon as it exits 0 with every declared output. A later failure in the same replay does not remove it. It never stores a failed compile, and it skips storing when the compiler's messages name a scratch path other than the source path in a diagnostic location. On a hit, it re-hashes every stored file, writes the outputs, and replays the recorded messages with the current source path. Any damaged or unusable entry is a miss. With `LEAN_CACHE_VERIFY=1` the front end compiles anyway and reports `verify-ok` or `verify-mismatch`. Every decision is logged on standard error as `CACHE <hit|miss|store|nostore|bypass|verify-ok|verify-mismatch> MODULE REASON`.

The cache never replaces a replay's checks: replays still check outputs, axioms and evidence. `lean_cache.py promote SOURCE TARGET` merges verified entries between stores, and `lean_cache.py verify STORE` re-hashes every entry. [`test_lean_cache.py`](test_lean_cache.py) runs these rules against a fake compiler.

## Pinned main 0.8.39 checkpoint

The main source baseline is `4e35331bcc`, with native solc `0.8.39+commit.ce47f2c8`, SolidCore `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0. The verified `4156bbe1c8` checkpoint covers INV-03 through INV-07 and INV-44 with the generated-model replay and its existing axiom audits. Continuing from it raises verified catalogue coverage from **45/74 to 52/74**. The denominator excludes removed INV-26. The shared INV-54 current replay now also discharges INV-21/51's pre-finalization claim premise: a guarded history derives positive-refund provenance, zero final fill, the INV-51 counter initialization and the INV-21 initial empty-claim updates. INV-02 now also passes the generated-model replay through the inspection harness, `maximumHealthyPriceOf` and `repBackedAmount`, retaining the original grid and representability premises and the overflow and voluntary-target witnesses. INV-40 passes the generated public fork getter, its private arithmetic helper and the current `SecurityPoolUtils` non-decision helper, with the original least-step arithmetic and frozen-genesis boundary values. INV-45 now passes the current generated public selector through the classifier, captured question-storage alias and complete scalar helper. Its original `scalarLabels` statement, `fuel+116` bound, storage and valid-tick premises, injectivity, monotonicity and endpoints are unchanged. INV-08 now passes `--with-stream-funded-history` from actual generated initialization, both funding kinds and interleaved checkpoints. The history derives physical readback, checked arithmetic and cumulative returned payments, with one final finite-prefix separation premise. Its complete frequency, final-balance, full-vesting and physical remainder theorems retain all 151 fixtures and earlier entrypoints. UNI-04 now passes `--with-universe-id` through the complete current public selector, production internal getter and `UniverseIds.child`, with exact two-word ABI encoding, Keccak and 248-bit truncation. Same-pair determinism and storage preservation hold for all valid input words; eight selector fixtures retain boundary and rollback behavior without assuming cross-pair hash injectivity. Compilation of a helper module alone is not counted as verification of a catalogue claim.

```sh
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-settlement --with-mask --with-labels
```

Mask and label selection now stages shared generic lemmas without requesting the fee-stream, index or threshold proof groups. Explicitly selected groups retain their auxiliary checks, including the fee-stream scenarios. `rawSignature` moved to its own model-binding module with its declaration and proof unchanged. Concrete binding modules import their models explicitly.

The INV-02 current source/Lean/Anvil checker and INV-48 current funding projection also pass on main. Their source pins follow the merged auction and clone-bound feed respectively. INV-02's generated refinement is now covered by `prove_inv32.py --with-index`; INV-48's generated refinement remains open. INV-48 still rejects raw price 1 at positive uncertainty; its funding theorem concerns successful quotes and assumes the canonical feed implementation.

| Remaining coverage | Claims | Concrete obligation |
| --- | --- | --- |
| Generated refinement or domain gap (1) | INV-48 | INV-48's generated endpoints remain historical, and unrestricted positive-price wording includes the raw-price-1 rejection. |
| Clause-level proof gap (4) | INV-09, 15, 20, 61 | Whole-transaction live-demand lift; the normative clock clause; bidding/cohort liveness; and the index storage/path refinement respectively. INV-61's root-first fee split and preview/payment agreement now pass on a represented tree, with complete current AST body checks; the storage traversal correspondence remains open. |
| Ambiguous wording (3) | INV-22, 50, 59 | The never-exceeds reading, per-fee versus aggregate release, and payout timing versus withdrawal amount. Existing witnesses and partial proofs remain applicable; no reading is silently chosen. |
| Catalogue wording conflict (1) | UNI-02 | The catalogue says there is no universe-registration condition, but the pinned source requires a nonzero REP token and rejects an unknown universe. `--with-fork-guards` checks the actual body prefix, symbolic registration/fork-time rejections and six public-selector witnesses. It now derives the positive fork-time read from the current physical mapping and proves complete zero-value public-call rejection with original-state rollback, including parameter cleanup and alias binding. Actual selector/name agreement now lifts the rejection through the public selector, including every incoming call-value branch and original-state rollback. Two new zero/one-value witnesses retain the four earlier selector fixtures. This supports UNI-01's already-forked refusal boundary; first-fork writes and the whole universe history remain open. Existing owner tests retain unknown-universe rejection and the inclusive question-end boundary. The broader wording remains open; no guard or claim is weakened. |
| No complete current-source replay mapping (13) | UNI-01, UNI-03, UNI-05–09, QST-01, INV-53, trading INV-38/55/56/62 | Related proofs and executable tests do not by themselves establish every clause of these catalogue entries. A current-source correspondence and claim-level coverage argument are still required. QST-01 now retains a current generated creation-clock boundary: at source-interpreter timestamp zero, two successful creations append the same ID twice; at timestamp one, the second call reverts and the count remains one. This is not a counterexample to a deployment-admitted clock history. A further generated reserved-bit refinement now executes the complete scalar classifier and public answer-name selector: any valid word with a bit in positions 240–254 returns `Malformed`, preserving storage, without tick-count, bounds, unit-byte or memory-cap premises. Four additional actual public-call fixtures retain both invalid-flag settings and boundary words. The complete current public scalar malformed selector now also covers every valid 256-bit answer: all private branches, actual packed ticks (including zero), named Boolean return and storage preservation, without a positive-tick or per-step execution premise. Seven further actual selector fixtures retain tick-count and sentinel storage. The categorical branch now completes that public classifier for all word-sized physical label counts; a pure decoder reconstructs canonical Invalid or the encoded scalar tick. A zero-label, zero-tick selector theorem admits only canonical Invalid, and eight further actual selector fixtures retain count/sentinel storage. Complete early scalar name selectors now cover canonical Invalid and every malformed word, with storage preservation and no display/unit/memory-cap premise. Eight paired-selector fixtures retain ticks/sentinel storage, including a zero memory cap. A full scalar name correspondence composes the decoder with the unchanged formatter and proves both actual public selectors agree on `Malformed` under its original physical storage/value/byte bounds; a pure numeric-label lemma excludes that reserved literal. The categorical name selector now follows actual dynamic string-array storage for every answer word, preserves storage and agrees with the actual malformed selector under explicit initial stored-byte and reserved-name premises. Five creation-backed selector fixtures retain label/registry counts. Positive-clock admissibility, complete registry history and derivation of scalar/categorical stored-question premises remain open; the claim is not weakened or counted complete. Trading INV-38 now has a partial `--with-lp-ledger` refinement: the complete current inherited `_update` and `_mint`/`_burn`/`_transfer` wrappers, the complete public `transfer` entrypoint, successful public `approve` correspondence, derived ordinary public-approval histories and physical lock preservation, exact mint/burn/transfer/allowance storage readback, ordinary authorization and lock-history models, and 72 native boundary fixtures (including two outside the unchanged ordinary-caller domain). Internal spending now derives physical allowance readback, and actual ordinary approval histories derive the zero physical allowance that makes a complete positive public lock-debit call revert before its transfer. Zero-value spending remains admitted. Successful complete public `transferFrom` calls now derive their allowance, endpoint and balance guards and exact storage result. Interleaved actual approvals and delegated transfers derive both physical ledgers, the ordinary call history and physical lock preservation from initial readbacks and one finite separation footprint. Direct transfers now join that actual interleaving history. The complete current public permit derives a nonce-plus-allowance effect, preserved LP books and ordinary authorization from one well-formed initial state and finite nonce-key separation. Ten new fixtures use real public-test-vector signatures and the built-in precompile; all 43 earlier fixtures remain unchanged. The actual four-method token history now derives all intermediate LP/allowance readbacks, ordinary authorization and well-formed maps from one initial state and one finite footprint, including interleaved permits. It proves physical minimum lock, positive bounded supply and subsequent positive-debit rejection, preserving zero-value spending. Six new mixed-call fixtures retain all 53 earlier fixtures. The history now additionally supports varying compatible block/transaction contexts at one fixed address; the earlier history embeds without dropping premises. Three further fixtures advance timestamps from 100 through 102 and retain all 59 earlier fixtures. The exact initializer prefix/getter/guard now lift through complete reentrancy, deadline and parameter-cleanup execution: a compatible zero-value public initialization call with positive bounded supply reverts with its original state. Actual token histories derive that bound and cannot reopen public initialization, without a guard-entry supply, clear-flag or valid-deadline premise. Four further selector fixtures retain all 62 earlier fixtures. Successful actual private mint/burn wrappers now derive their endpoint, overflow and balance guards. A combined history interleaves those wrappers with the complete four-method token calls and derives both physical ledgers, well-formed maps, minimum lock, positive bounded supply and subsequent public debit/reinitialization refusal from one initial state. Ordinary burns retain `src ≠ lock`; a new executable counterexample confirms that the private burn wrapper itself permits burning the lock. Four mixed fixtures retain all 66 earlier fixtures. Actual execution of both private seed mints now derives the initialized books, nonzero recipient and scale word bound, including a recipient equal to the lock. A seeded history incorporates actual ordinary pre-seed approvals/permits and later token/mint/burn calls, deriving its initial `Calls` witness and every later readback from one zero pre-seed LP ledger and ordinary authorization/readback state. Its physical minimum lock and public debit/reinitialization refusals no longer require an initial LP call-history witness. Two seed fixtures retain all 70 earlier fixtures. The pinned source census binds all LP writers and mint/burn sites; successful public initialization and pair liquidity-call/callback correspondence remain open, so coverage is unchanged. |

The historical INV-02 generated binding exits the compiler with SIGSEGV when it selects the absent production getter. The current entrypoint instead requires the complete helper-chain refinement and does not compile that obsolete binding. The old INV-40 getter bindings are also historical: the current threshold entrypoint requires its private and library helper refinements. The INV-08 search binding still rejects its old shape. Historical INV-45 library and getter bindings also reject their old shapes, but are now optional sources: `--with-labels` requires the current public refinement instead, while `--with-scalar-core` remains helper-only. These are recorded migration failures, not evidence that the revised arithmetic claims are false.

Historical INV-54 OpeningWrites and PrefixExecution pass with the original typed-model digests and exact axiom checks. Their per-module compilation deadline is 600 seconds. Keep `LEAN_CACHE_LOG` outside captured Lean output: cache diagnostics on standard error otherwise contaminate the byte-exact typed-body digest when a replay merges standard error into standard output.

Historical INV-64 LiveRescue and PublicOpening also pass their original source, external-token-record and exact axiom checks. Replay the proof tree at `f453dccd9396942b6e8483b02995d9b3d966c32f` with solc 0.8.35, using the original contract/no-deployment-manifest revisions `007d38df2d340043442fd757e9dc2a3a08d80bff` and `a85ae3acd42f6a9ca40bd4bd1c3f5f0cee7e96ea` respectively. The catalogue and primary deployment manifest are the `04ba74ac8c` evidence snapshot. Supply the digest-checked cached records through `--records`. These archives avoid substituting main's 0.8.39 source binders into a historical 0.8.35 dependency build. The four repaired Lean proof files used by these closures are byte-identical at that migration checkpoint and the current checkout. These historical passes do not add current-main catalogue claims to the tally.
