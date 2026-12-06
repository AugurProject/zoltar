# Fork accounting under the documented universe identity assumption

The [catalogue](../../../../docs/reference/invariants.html) refers readers to the protocol security model. [Assumption A27](../../../../docs/reference/security-model.html#assumption-a27) assumes collision resistance at the truncated hash widths used by the protocol and explicitly identifies colliding universes as a failure boundary. The coordinator derives its child key using the native source ID and full raw outcome.

[UniverseIdentity.lean](UniverseIdentity.lean) formalizes the accounting on executions outside that failure boundary. Its premise concerns only the source/outcome pairs present in the committed choices and, for an INV-11 read, the queried pair. Repeated choices of the same pair are allowed. The proofs derive the accounting premises from equality of those observed identities:

- For INV-11, the branch getter returns the sum of commitment exported for that source and outcome, and the floor of frozen cash times that sum divided by frozen commitment. Reordering the same selected exports preserves both values at equal frozen inputs. The underlying [allocation proof](../../inv11/CashAllocation/README.md) also identifies that gross amount at branch start.
- For INV-12, no foreign source can have contributed to one of the source’s chosen child keys. On full coverage the first neutral funding is bounded by the number of nonempty keys minus one, and by the number of chosen outcomes minus one. The [partial-choice execution](../PartialChoiceExecution/README.md) supplies the separate existential case.

Collision resistance is a computational security assumption. It gives no mathematical guarantee that the truncated route is injective on arbitrary inputs. These are deterministic theorems conditional on distinct identities in the specified finite observations. No probability estimate or cryptographic proof is supplied. The inherited source correspondence and committed execution premises are documented in [BranchCount](../BranchCount/README.md).

Run from the repository root with native Lean 4.36.0 and solc 0.8.35:

```sh
python3 -IB formal/solidcore/inv12/UniverseIdentity/replay.py --lean "$lean" --solc "$solc"
```
