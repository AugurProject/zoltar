# INV-16 native preparation

> **Historical on main `4e35331bcc`.** This runner is not ported: it requires its sources to match `f1d6ec0a03` and binds the IR of `SecurityPool.prepareForkChild` as a `getChildUniverseId`/`getRepToken`/`deployChild` sequence. Main's `prepareForkChild` (`SecurityPool.sol:229-233`) calls `zoltar.ensureChild(parent, outcome)` instead, so the native child certificate must be rebuilt. The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

This package derives the Zoltar universe row at the successful
`SecurityPoolForkCoordinator._prepare` setup cut. The result gives the exact
parent, raw outcome, and nonzero native REP token for the requested child. It
feeds that result into the published `PrepareHistory` and `SetupWrites`
proofs.

## Proof

- `canonicalKey` proves that INV-11's natural-number key and INV-16's
  bitvector key agree. It connects the two big-endian ABI words, the shared
  Keccak implementation, and truncation to 248 bits.
- `resolve` uses INV-11 installation provenance to select a committed
  `DeployChild` receipt. A zero token at the pool guard selects the
  installation at the current cut inside the pool call. A nonzero guard
  selects a receipt strictly before that cut from the entry history, and
  the two token operands agree.
- `keyCheck` compares the actual finite list of installation requests for
  the configured Zoltar and authenticated prepare requests. Equal native
  keys require equality of both the parent and the raw outcome. An exact
  repeated request is allowed. The stronger check is needed because
  INV-11's coordinator ownership check permits same-parent aliases.
- `installedRow` gets the fields from the five ordered native row writes,
  including the packed address and parent writes. `retention` checks the
  subsequent account and slot addresses through the pool return. On reuse,
  that suffix also includes intervening writes before entry. The model
  computes the row at the cut from these writes.
- `certifiedFields` supplies the exact readback at a
  `PrepareHistory.FreshCut`. `committedPreparation` applies the published
  setup and tail theorem. `siblingReadback` composes two such certified cuts
  in one committed coordinator history and invokes the published siblings
  theorem. The coordinator's prepared shortcut is a separate theorem. It
  returns the existing child and unchanged world without a new token
  observation.

The fixture uses forked genesis, question 42 with two categorical labels,
and raw outcomes 0 (Invalid) and 1 (the first label). Lean checks that the
two real Keccak child keys are distinct and nonzero, proves native creation
for the Invalid child and reuse of the earlier installation for the other
child, and checks their exact native rows. The executable fixture runs the
two setup and tail transitions in sequence, reads `(true, 0)` and
`(true, 1)` from the same coordinator store, then takes the prepared
shortcut. The symbolic siblings theorem takes the published storage
separation and tail premises.

## Proof boundary

The key check and native row preservation check are finite certificates.
Native key identity is a checked property of the supplied history. The
storage check compares physical 256-bit slot addresses, so it accounts for
aliases between mapped rows, adjacent struct fields, and other writes by
the same account. It conservatively requires the three protected words to
be untouched after installation. The published coordinator proofs retain
their own root, setter, and map representation and separation premises.

The source binding checks the compiler profile, storage layout, and
selected IR fragments for the coordinator and native operations. The
remaining EVM-to-source premise is that a successful execution of the
configured deployments supplies the stated projection. This includes
authenticating the call sites, the child-key and token operands, the guard
read and setup return order, the receipt emitter and ordered committed row
writes, and the complete intervening account writes. It also includes
identifying the configured contracts and their successful nested calls,
discarding reverted effects, and linking the parent fork-time and question
reply and the coordinator tail to their actual read cuts. The fixture
exercises the projected source model with concrete admissible inputs.
Compiler-fragment checks establish the source and layout linkage. A
refinement theorem from arbitrary EVM runs would need to construct and
authenticate the projection, including the `CREATE2`, initialization,
capital ledger, and fork import call boundaries.

## Focused replay

Follow the [pinned SolidCore checkout and Lake build instructions](../../inv11/GrossExecution/README.md#replay) through the Lake build. The inherited INV-11 catalogue check also requires Chromium. Put `chromium` on `PATH` or set `CHROMIUM` to its executable path. From the Zoltar checkout, use the resulting `core` directory and the same pinned tools. The native-key checker verifies six prebuilt module hashes. The runner rebuilds the Zoltar proof dependencies in scratch.

```sh
python3 formal/solidcore/inv16/NativePrepare/replay.py \
  --lean "$(command -v lean)" \
  --solc "$(command -v solc)" \
  --solidcore "$core"
```

The runner authenticates the published inputs at `f1d6ec0a03`, rebuilds the
imported proof closure, checks the native Solidity links with solc, and
compiles the package and fixtures in a temporary directory. It audits
reported Lean axioms against the standard kernel dependencies.
