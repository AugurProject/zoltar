# INV-39 checked initializer cap

This package extends CommittedWrites at baseline `2ab8fc01d4`. For a successful
checked public `initialize` on a uint248 child key, `publicCap` reads back the
uint256 argument from the returned state's theoretical supply slot.
`publicPrefix` starts with actual dispatch and the certified parameter bindings,
follows the cleanup assignments and factory authority check, and reaches the certified
metadata tail. `suffixStorage` follows the actual decimal conversion and both
metadata writes, reads the cap local, executes the lowered cap assignment, and
frames the initialization event and return packaging.

The generic storage result retains the upper byte of the packed universe slot.
`checkedInitializer` builds the existing CommittedWrites initializer
certificate when that slot starts at zero. `constructorInitializer` and
`checkedInstall` derive that fact from the actual checked constructor exit's
existing storage certificate. `checkedInstall` uses the actual receiver and
pre-install parent snapshot and builds the existing chronological edge used by
`committedHeadroom`. It also reads the snapshot back from the installed account.

The frame is conditional on `MetadataSeparated` and the existing participant
slot separation. Comparisons are against normalized concrete slots of the two
scalar writes, metadata headers, and metadata chunks, including the cleanup
range computed from each preceding header. The cap store uses the existing
separation between theoretical supply, circulation, and participant balances.
This needs no global hash injectivity.

The initializer replay and cap readback are derived at this checked-call
boundary. A full factory or EVM trace implication still requires the adapter
to supply the enclosing commit boundary, canonical creation and registry
observations, the constructor storage and immutable certificate, the checked
initializer invocation using the observed snapshot, and scoped separation.
The existing premises on subsequent calls and the remaining journal edges also
apply.

## Focused replay

Run `bash replay.sh` with `SOLIDCORE` set to the [CommittedWrites compiler build](../CommittedWrites/README.md)
and `INV39_CACHE` set to its trusted staged baseline helper source and olean
directory. Set `LEAN`, `SOLC`, and `FORGE` as needed for Lean 4.36.0, native solc
0.8.35, and Foundry. The [shared compile cache](../../inv-pr3/README.md#shared-compile-cache) can reuse
helper compiles whose inputs match exactly.

Earlier packages include historical marker, movement, and authorization proofs.
The replay checks their helper source hashes and recompiles only the initializer
declarations it uses, preserving the selected proof text. The published body
binding is checked afresh against the lowered model.

The replay checks the pinned Solidity closure, exact factory call and
registry/snapshot assignments, token supply writers, layout, balance writers,
and the exact 23 REP selectors. It freshly lowers REP, checks the expected
digest and imported helper sources, builds the checked initializer certificates
against that model, and recompiles the CommittedWrites dependencies and this
package. The install example executes the constructor and initializer for child
1 with parent 0's snapshot of 10. It applies `checkedInstall` and checks
that the installed account reads 10 while the child's own snapshot reads
zero. The recursive axiom audit prints the dependency set of each proof
root and checks it against the pinned CommittedWrites axiom set.
