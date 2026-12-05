# INV-43 RoundTrip replay evidence

| Input | Identity |
| --- | --- |
| Zoltar Git commit | `521ff4b25d7ba119e2ae18e10ac50df3a1358db7` |
| NamedDeposit Lean blob | `a2fa5625772e7787789f71601a39a4025af5fc1b` |
| Catalogue HTML blob | `8c83f57bc8b388976cd1c228541753e6508a0c4f` |
| CreationCodeStorage Solidity blob | `749430a1ed552e36a854e491fa70e4ca00dade4d` |
| SolidCore base Git commit | `6f899b80263ba63aa69b46aed4907c9e37e0b06e` |
| Patched SolidCore Lean tree SHA-256 | `4208210695826da3aff3fee94d85e16c1dc8a8c00bc1b4ffd89b75acca533f7d` |
| Lean | `4.28.0`, commit `7e01a1bf5c70fc6167d49c345d3bf80596e9a79b` |
| solc | `0.8.35+commit.47b9dedd.Linux.g++` |

The table records the original replay environment. The current [replay instructions](README.md#replay) use a fork commit with the same SolidCore Lean tree digest.

The parent replay rebuilds the INV-43 Lean modules from the committed
proof sources and hash-checked source extraction. The dependency
oleans come from the supplied cache. The exact catalogue title and
property were compared against the pinned HTML blob. The shell
runner passed `bash -n`.

The end-to-end replay exited successfully. It rebuilt all 29 parent
modules, including the parent axiom audit, and checked the new theorem
with Lean warnings treated as errors. After the review clarified the constructor
comment, the final theorem was rebuilt against those same parent objects.
The final source digest and axiom report follow.

```text
a9fa4c5250c3f8cf9a33d8675c734d10854d9381b70da176c043e644869e8d33  RoundTrip.lean
'Inv43RoundTrip.checkedRoundTrip' depends on axioms: [propext,
 Classical.choice,
 Lean.ofReduceBool,
 Lean.trustCompiler,
 Quot.sound]
OK Inv43RoundTrip.checkedRoundTrip
```

The axiom report covers the Lean proof. Successful creation is an
explicit semantic premise of the theorem.
