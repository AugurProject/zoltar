import Inv08ReleaseQuote
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08
/-- Scalar storage variables of the fee-stream contract used by the proofs. -/
inductive Field
  /-- `lastEthIntegralNumerator`, the collateral release cursor. -/
  | ethCursor
  /-- `lastRepIntegralNumerator`, the REP release cursor. -/
  | repCursor
  /-- `rewardDuration`, the shared vesting duration. -/
  | duration
  /-- `outstandingEth`, the funded collateral not yet released. -/
  | ethOut
  /-- `outstandingRep`, the funded REP not yet released. -/
  | repOut
  /-- `releasedThrough`, the last release time. -/
  | through
  /-- `releasedExpiryId`, the expiry record settled by the last release. -/
  | settled
  /-- `lastExpiryId`, the newest expiry record. -/
  | latest
  /-- `deferredEth`, stale collateral held for withdrawal. -/
  | ethDeferred
  /-- `deferredRep`, stale REP held for withdrawal. -/
  | repDeferred
/-- Solidity storage variable name of each field. -/
def Field.name : Field → String
  | .ethCursor => "lastEthIntegralNumerator" | .repCursor => "lastRepIntegralNumerator"
  | .duration => "rewardDuration" | .ethOut => "outstandingEth" | .repOut => "outstandingRep"
  | .through => "releasedThrough" | .settled => "releasedExpiryId" | .latest => "lastExpiryId"
  | .ethDeferred => "deferredEth" | .repDeferred => "deferredRep"
/-- Storage slot of each field; the four packed `uint48` fields share slot 0. -/
def Field.slot : Field → Nat
  | .ethCursor => 5 | .repCursor => 6 | .ethOut => 1 | .repOut => 2
  | .ethDeferred => 3 | .repDeferred => 4 | _ => 0
/-- Byte offset of each field within its slot. -/
def Field.offset : Field → Nat
  | .duration => 18 | .settled => 12 | .latest => 6 | _ => 0
/-- Byte width of each field: 6 for the packed `uint48` fields, 32 otherwise. -/
def Field.width : Field → Nat
  | .duration | .through | .settled | .latest => 6 | _ => 32
/-- Storage descriptor of field `k`; `fieldLookup` matches it against the generated layout. -/
def Field.field (k : Field) : StorageField :=
  { name := k.name, slot := k.slot, ty? := some .uint256, layout? := some (.scalar .uint256),
    packedOffset := k.offset, packedBytes := k.width }
private def matchesField (k : Field) : Option StorageField → Bool
  | some ⟨name, slot, some .uint256, some (.scalar .uint256), false, off, width, false⟩ =>
    name == k.name && slot == k.slot && off == k.offset && width == k.width
  | _ => false
private theorem decode (k : Field) (f : Option StorageField) (h : matchesField k f) : f = some k.field := by
  unfold matchesField at h
  split at h
  · simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨rfl,rfl⟩,rfl⟩,rfl⟩ := h
    rfl
  · contradiction
theorem fieldLookup (k : Field) : model.core.context.storageField? k.name=some k.field := by
  apply decode
  cases k <;> native_decide
/-- Word currently stored in field `k` of state `s`. -/
def stored (s : State) (k : Field) := s.loadFieldWord k.field
theorem reads (c : Context) (r : Runtime) (k : Field) (fields : c.storageFields=model.core.context.storageFields) :
    Inv40.Reads c r (.storageRead .ref k.name []) (stored r.state k) := by
  have lookup : c.storageField? k.name=some k.field := by
    change c.storageFields.find? _ = _
    rw [fields]; exact fieldLookup k
  have word : r.loadStorageField c k.name=.ok (.word (stored r.state k)) := by
    unfold Runtime.loadStorageField
    rw [lookup]
    rfl
  intro fuel enough
  cases fuel with
  | zero => simp [Expr.orderFuel] at enough
  | succ n =>
    rw [Expr.evalFuel]
    change (do let v ← liftM (r.loadStorageField c k.name); pure (v,r)) = _
    rw [word]; rfl
end Inv08
