import Uni03GenesisSuccess
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis
private def clockSeparated : Bool :=
  decide (Shared.norm (Uni02.universeSlot 0)≠Shared.norm 2) &&
  decide (Shared.norm (Uni02.universeSlot 0)≠Shared.norm 6)
theorem clockSeparation : Shared.norm (Uni02.universeSlot 0)≠Shared.norm 2 ∧
    Shared.norm (Uni02.universeSlot 0)≠Shared.norm 6 := by
  have checked : clockSeparated=true := by native_decide
  unfold clockSeparated at checked
  simp only [Bool.and_eq_true] at checked
  exact ⟨of_decide_eq_true checked.1,of_decide_eq_true checked.2⟩

theorem clockAfter (s : State) (time amount : Nat) :
    (postState s time amount).loadSlot (Uni02.universeSlot 0)=s.loadSlot (Uni02.universeSlot 0) := by
  unfold postState
  split
  · rw [Inv08.slotAfter,ite_eq_right (Ne.symm clockSeparation.2)]
  · rw [Inv08.slotAfter,ite_eq_right (Ne.symm clockSeparation.1)]

theorem outsideAfter (s : State) (time amount key : Nat)
    (frozen : Shared.norm 2≠Shared.norm key) (burned : Shared.norm 6≠Shared.norm key) :
    (postState s time amount).loadSlot key=s.loadSlot key := by
  unfold postState
  split
  · rw [Inv08.slotAfter,ite_eq_right burned]
  · rw [Inv08.slotAfter,ite_eq_right frozen]

theorem countersAfter (s : State) (time amount : Nat) (F : s.loadSlot 2<R)
    (budget : accepted s time amount=true) :
    (postState s time amount).loadSlot 2=(if time=0 then s.loadSlot 2 else s.loadSlot 2-amount) ∧
    (postState s time amount).loadSlot 6=(if time=0 then s.loadSlot 6+amount else s.loadSlot 6) := by
  have subFit : s.loadSlot 2-amount<R := lt_of_le_of_lt (Nat.sub_le ..) F
  by_cases zero : time=0
  · have fit := (acceptedGuards s time amount).mp budget |>.1 zero
    simp only [postState,ite_eq_left zero]
    constructor
    · rw [Inv08.slotAfter,ite_eq_right (by decide : Shared.norm 6≠Shared.norm 2)]
    · rw [Inv08.slotAfter,ite_eq_left rfl,show Shared.norm (s.loadSlot 6+amount)=s.loadSlot 6+amount from Nat.mod_eq_of_lt fit]
  · simp only [postState,ite_eq_right zero]
    constructor
    · rw [Inv08.slotAfter,ite_eq_left rfl,show Shared.norm (s.loadSlot 2-amount)=s.loadSlot 2-amount from Nat.mod_eq_of_lt subFit]
    · rw [Inv08.slotAfter,ite_eq_right (by decide : Shared.norm 2≠Shared.norm 6)]

theorem wordsAfter (s : State) (time amount : Nat) (F : s.loadSlot 2<R) (B : s.loadSlot 6<R)
    (budget : accepted s time amount=true) : (postState s time amount).loadSlot 2<R ∧ (postState s time amount).loadSlot 6<R := by
  obtain ⟨frozen,burned⟩ := countersAfter s time amount F budget
  rw [frozen,burned]
  by_cases zero : time=0
  · simp only [ite_eq_left zero]
    exact ⟨F,((acceptedGuards s time amount).mp budget).1 zero⟩
  · simp only [ite_eq_right zero]
    exact ⟨lt_of_le_of_lt (Nat.sub_le ..) F,B⟩

theorem successfulReadback (fuel : Nat) (c : Context) (r post : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R)
    (run : Stmt.eval (fuel+3) model.core.table c r after=pure (.normal post)) :
    post.state.loadSlot 2=(if time=0 then r.state.loadSlot 2 else r.state.loadSlot 2-amount) ∧
    post.state.loadSlot 6=(if time=0 then r.state.loadSlot 6+amount else r.state.loadSlot 6) ∧
    post.state.loadSlot (Uni02.universeSlot 0)=r.state.loadSlot (Uni02.universeSlot 0) ∧
    post.state.loadSlot 2<R ∧ post.state.loadSlot 6<R := by
  obtain ⟨budget,rfl⟩ := successful fuel c r post time amount fields checked clock look F B A run
  obtain ⟨frozen,burned⟩ := countersAfter r.state time amount F budget
  obtain ⟨ff,bf⟩ := wordsAfter r.state time amount F B budget
  exact ⟨frozen,burned,clockAfter r.state time amount,ff,bf⟩

#print axioms countersAfter
#print axioms successfulReadback
end Uni03.Genesis
