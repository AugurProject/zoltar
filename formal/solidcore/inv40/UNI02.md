# UNI-02: current fork-admission guard boundary

[Catalogue claim](../../../docs/reference/invariants.html#uni-02) · [Proof entrypoint](Uni02Proved.lean)

The catalogue's statement that Zoltar imposes no universe-registration condition
conflicts with the pinned source: `forkUniverse` requires the selected universe's
REP token to be nonzero and reverts with `Unknown universe` otherwise. This
checkpoint preserves that guard and records the conflict. It does not count the
complete UNI-02 claim as verified or reinterpret its wording.

`Uni02.sourcePrefix` checks the current generated public function's complete
prefix: all three parameter cleanups, the universe storage alias, the
already-forked guard and the compound token-registration guard. The remaining
statements are an explicit suffix, rather than a checked full-body refinement.
The signature check binds the function name, selector `0x022c590f`, nonpayability,
three parameters, uint248/uint256/uint256 ABI cleanup widths and empty returns.

`forkGuardRejects` proves that a positive representable fork-time read causes the
actual existing-fork guard to revert. `tokenGuardRejects` proves that a zero token
read causes the actual compound registration guard to revert. Both preserve the
entry runtime. These guard lemmas retain their explicit storage-read observations
and use only standard Lean axioms.

`publicForkDenied` now derives the fork-time observation from the actual current
`universes` mapping layout and captured alias. For every valid universe ID and
word-sized question/ceiling, a positive source-word fork time makes the complete
zero-value public `forkUniverse` call revert with `Universe already forked` and
its original state. Parameter cleanup, alias binding, guard execution and public
rollback are included. No guard-entry read observation or foreign-call premise
is assumed. The source-word read normalizes its key and masks the full 256-bit
field, including on raw interpreter maps.

`forkSelectorFound` checks selector/name agreement across the actual function
table. `publicForkSelectorDenied` therefore gives the same complete rejection
through selector `0x022c590f`. `publicForkSelectorDeniedAnyValue` additionally
covers every incoming call-value branch: accepted values reach the existing-fork
guard, while rejected values return the original state through the early
nonpayable check. The original zero-value theorem remains unchanged.

This also establishes UNI-01's already-forked refusal boundary. The first
successful fork's writes and the complete universe history remain open, as do
UNI-02's question-admission clauses and the wording conflict above. Catalogue
coverage is unchanged. No calldata-decoder, bytecode or gas theorem is claimed.

Four native fixtures execute the complete public selector with an empty
interaction responder: two unknown-universe inputs return `Unknown universe`,
and two physical nonzero fork-time slots return `Universe already forked`.
The latter include genesis and a nonzero universe ID. All retain a sentinel
storage slot, and no question-contract interaction is required before rejection.
Two additional selector fixtures compare value one (empty nonpayable revert)
with value zero (`Universe already forked`), preserving both a sentinel and the
fork-time slot. All four earlier witnesses remain unchanged, for six in total.
Recursive audits allow only standard axioms and Boolean native-evaluator facts
for the generated checks and fixtures.

The source baseline, compiler and toolchain remain main `4e35331bcc`, native solc
`0.8.39+commit.ce47f2c8`, SolidCore
`e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0.
The existing [current source checker](Current/bind_source.py) pins the 19-file
coordinator/utility closure containing `Zoltar.sol`. The checked model comes from
`check_contracts.py`; these are source-interpreter proofs, not bytecode or gas
proofs. No protocol code, source pins, previous proofs or counterexamples change.

```sh
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-fork-guards
bash formal/solidcore/inv40/Current/replay.sh
```

The option requests the current Zoltar model and the mandatory trading math
harness. It preserves explicit complete universe-ID, threshold and full-stream
requests; it does not request the threshold utility or the stream, settlement
and index models on its own.

The existing compiled owner tests also retain unknown-universe rejection before
and after genesis forks, rejection without mutation for uninitialized universes,
and rejection before a question's end with success at and after equality:

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'forkUniverse rejects an unknown universe|forkUniverse rejects uninitialized universes|forkUniverse rejects before question end' \
  ./solidity/ts/tests/zoltar.test.ts
```
