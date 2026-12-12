# INV-49 at wrapper return

For a successful canonical reporting-triggered fork, let `e > 0` be the opening visible escrow and `T` the threshold read by the reporter. At return from `QuestionForker.forkZoltarWithOwnEscalationGame`, the payer has lost exactly `max(0,T−e)` REP, the winning-claim inventory is unchanged, and the admitted question holds `max(e,T)−⌊T/forkBurnDivisor⌋`. Every other universe/question key retains its visible opening balance. [Catalogue](../../../../docs/reference/invariants.html#inv-49) · [Lean statement and proofs](Admission.lean)

- `child` obtains those four observations from the committed child route, with the selected child installation and opening freeze state derived from its journal. [Child admission and opening history](../OpeningState/README.md)
- `genesis` derives the coordinator's fresh branch from the same opening timestamp used by admission. A reachable coordinator freeze requires a nonzero timestamp at that key, while admission read zero. The first seal converts the remaining reporter inventory. The coordinator's capital and settlement work preserves the reporter and token state. The second seal computes a zero remainder, and the wrapper suffix preserves both balances and claims. The proof transfers the first-seal accounting equations to the returned book and token. [Genesis funding](../GenesisFunding/README.md) · [Activation footprints](../Activation/README.md)
- `configuredRep` specializes the genesis theorem to the configured Yes and No REPv2 implementations on their completed-parent-fork getter arm. The checked example starts at escrow 12 and threshold 20. The payer supplies 8, the admitted question retains 16, and the foreign key and all claims are preserved. [Configured token behavior](../GenesisFunding/ExternalRep.lean)

## Correspondence premises

The source projection takes a successful authenticated wrapper call with the canonical modules installed at the observed addresses. It uses the actual live escrow, point update of the question map, checkpoint history, custody and allowances, ordered successful calls, clock readings and post-maturity inventory for that invocation. Arithmetic guards, sufficient REP, distinct ordinary participants, and the linked activation storage contexts are premises of the committed route. The journal must describe the same constructed coordinator and native universe across committed writes and reverted calls. The four conclusions hold for every such projection. Establishing them for a particular EVM transaction requires deployment and trace correspondence, including faithful reads of persistent-map and frozen-history storage. The theorem makes no claim that any given game reaches the fork threshold.

For external REPv2, application requires its installed token, universe and Augur logger identities, successful logger authorization, a nonzero parent and Augur time at or past its fork end during the call. Source and runtime records identify both configured tokens. An arbitrary constructor-supplied genesis token requires evidence for the transfer, approval, callback and stable supply behavior in `TokenBehavior`. [External records and execution boundary](../GenesisFunding/README.md#configured-mainnet-repv2-after-its-parent-fork)

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.35 available, run

```sh
bash formal/solidcore/inv49/Admission/replay.sh
```

Set `LEAN` and `SOLC_035` to select the binaries. The replay performs the genesis funding build, checks the literal catalogue wording, reruns the opening writer inventory and activation footprint checks on the complete Solidity compiler input at `007d38df2d`, then kernel-checks the route theorems and shortfall example and compares their axiom reports. To verify the configured REPv2 records independently, run `python3 -IB formal/solidcore/inv49/GenesisFunding/check-external.py`, or supply its `--records DIRECTORY` argument for cached records.
