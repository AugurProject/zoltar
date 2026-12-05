import Source

namespace Inv59.Collection

open Source

private def before : Cash := ⟨7, 11, fun _ => 0, fun _ => 0⟩
private def capitalLedger (id : Nat) : Nat := id + 40
private def dropped : Cash := {before with escrow := 0, pending := 18}

theorem dropped_credit_witness :
    mint capitalLedger 2 before = some (dropped, []) ∧
    ¬ Routed before dropped (capitalLedger 2) 7 := by
  constructor
  · rfl
  · intro h
    have wrong := congrFun h.assigned (capitalLedger 2)
    simp [before, dropped, addAt] at wrong

#print axioms dropped_credit_witness

end Inv59.Collection
