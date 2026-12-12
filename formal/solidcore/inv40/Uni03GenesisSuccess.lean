import Uni03GenesisAllCases
open SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

theorem acceptedGuards (s : State) (time amount : Nat) : accepted s time amount=true ↔
    (time=0 → s.loadSlot 6+amount<R) ∧ (time≠0 → amount≤s.loadSlot 2) := by
  by_cases zero : time=0 <;> simp [accepted,zero]

theorem successful (fuel : Nat) (c : Context) (r post : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R)
    (run : Stmt.eval (fuel+3) model.core.table c r after=pure (.normal post)) :
    accepted r.state time amount=true ∧ post={r with state:=postState r.state time amount} := by
  rw [afterTransferAll fuel c r time amount fields checked clock look F B A] at run
  unfold outcome at run
  split at run
  · rename_i yes
    refine ⟨yes,?_⟩
    cases run
    rfl
  · cases run

theorem successIff (fuel : Nat) (c : Context) (r : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R) :
    (∃ post, Stmt.eval (fuel+3) model.core.table c r after=pure (.normal post)) ↔ accepted r.state time amount=true := by
  constructor
  · rintro ⟨post,run⟩
    exact (successful fuel c r post time amount fields checked clock look F B A run).1
  · intro yes
    refine ⟨{r with state:=postState r.state time amount},?_⟩
    rw [afterTransferAll fuel c r time amount fields checked clock look F B A,outcome,ite_eq_left yes]

#print axioms acceptedGuards
#print axioms successful
end Uni03.Genesis
