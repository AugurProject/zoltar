# INV-43 Creation bytecode round trip

The [catalogue](../../../../docs/reference/invariants.html#inv-43) states:

> Storing then loading any supported creation bytecode preserves every byte. The first carrier has a STOP byte and the first `⌊length/2⌋` bytes. The second has a STOP and the rest. A one-byte input therefore has a STOP-only first carrier.

[The Lean theorem](RoundTrip.lean), `Inv43RoundTrip.checkedRoundTrip`,
covers every `List UInt8` of length 1 through 49,150. It quantifies over
both successful creation replies, returns the addresses in store order,
and proves both code-image equalities and load equality at those addresses.
The one-byte case is explicit. Payload bytes are arbitrary and remain
inert inside the STOP-prefixed carriers. Each half has at most 24,575
bytes, so each prefixed image has at most 24,576 bytes.

## Proof and semantic boundary

1. The committed [NamedDeposit proof](../Inv43/NamedDeposit.lean) checks
   the source store, including the split, both constructor calls and
   their collected results. Each constructor saves its payload length
   before writing STOP in the last byte of the header and returns from
   that byte through the end of the payload.
2. `SuccessfulCreate` states the ordinary successful CREATE rule for
   this zero-value fragment. Given a fresh recipient and a constructor
   that returns an arbitrary image without modifying existing accounts,
   the rule returns the recipient address and deposits that image there.
   This restriction applies because the pinned CreationCodeChunk body uses only MLOAD, MSTORE8 and RETURN. The collected result retains only the image. The account-map update in `install` preserves other accounts' code, including the
   creator's code when its nonce advances. This is the trusted source
   language interpretation of successful creation. The rule has no
   dependency on chunk names, splits, byte values or the desired load
   result. The source reply uses empty return data and normalized zero
   returned gas.
3. `asResponder` connects each use of that rule to the checked
   responder. The first reply resumes store and the second creation
   uses its post-world. Instantiating `checkedNamedDepositToLoad` supplies
   both `CanonicalReply` witnesses from the checked constructors and
   the rule. The account frame and recipient nonce prove that the
   second deposit preserves the first code image. The final store
   world exposes both images at the addresses actually returned.
4. The source-extracted load model, `CarrierLoad8614.load`, uses the two code sizes to model allocation. Its copy operations skip the
   leading byte of each and copy the halves into consecutive ranges.
   For length one, the first range is empty and the first carrier
   contains only STOP.

The theorem is conditional on successful store and paired load in the
final store world. The model exposes zero call value, enough evaluation
fuel, sufficient allocation allowance, destination layout and pointer
room. Successful CREATE supplies fresh addresses against the actual
pre-world of each step. No separate protocol-specific account-image or
preservation assumption is needed. A caller that retains the addresses
and reads later must supply that same pair and preserve their code
through the intervening execution. The theorem covers the paired source
operations. Caller wiring, rollback, concrete gas, address derivation
and deployed-bytecode refinement are outside its scope.

## Replay

Run from the checkout with Lean 4.28.0, solc 0.8.35 and the built
SolidCore dependency described in the [parent replay](../README.md):

```bash
SC=/path/to/built/solidity-lean \
SOLC_035=/path/to/solc-0.8.35 \
LEAN=/path/to/lean-4.28.0/bin/lean \
bash formal/solidcore/inv43/RoundTrip/replay.sh
```

The runner extracts the parent INV-43 proof from Git at
`521ff4b25d7ba119e2ae18e10ac50df3a1358db7`. It extracts the SolidCore
source pin from the supplied dependency's Git objects and applies the
repository patch from that same Zoltar commit in scratch space. Set `SC_BUILD` to the built
`.lake` directory if it is separate from the SolidCore Git checkout. The runner
runs the committed parent replay, which verifies the Solidity, patched
Lean tree, importer inputs and regenerated proof inputs, then checks
the new theorem and its axiom allowlist. It trusts the cached dependency
oleans and Lean's compiler for the inherited closed native checks.
See [replay evidence](EVIDENCE.md) for the recorded invocation.
