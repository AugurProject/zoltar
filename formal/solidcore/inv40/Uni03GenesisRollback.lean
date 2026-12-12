import Uni03GenesisReadback
open SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

theorem reverted (fuel : Nat) (c : Context) (r post : Runtime) (time amount : Nat) (err : RevertData)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R)
    (run : Stmt.eval (fuel+3) model.core.table c r after=pure (.reverted post err)) :
    post=r ∧ err=RevertData.overflow := by
  rw [afterTransferAll fuel c r time amount fields checked clock look F B A] at run
  unfold outcome at run
  split at run
  · cases run
  · cases run
    exact ⟨rfl,rfl⟩

#print axioms reverted
end Uni03.Genesis
