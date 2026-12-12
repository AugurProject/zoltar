import Rep039MintMovement
import Rep039MintGuard
import Inv39Terms
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Rep039.Mint
open Inv39

theorem mintEffects (n : Nat) (c : Context) (r : Runtime) (A : Nat → Prop) (b : Balances) (addr val : Nat)
    (account : r.lookupLocal? "account"=some (.word addr)) (qty : r.lookupLocal? "valueAttoRep"=some (.word val))
    (valid : addr<2^160) (nonzero : addr≠0) (seen : A addr) (sep : SlotSeparation A) (book : Books A r.state b)
    (allowed : total b+val≤r.state.loadSlot theoretical.slot) (fit : r.state.loadSlot theoretical.slot<R)
    (fields : c.storageFields=model.core.context.storageFields) (events : c.eventDecls=model.core.context.eventDecls) :
    ∃ next,Stmt.eval (n+16) model.core.table c r effects.value=pure (.normal next) ∧
      Books A next.state (setBalance addr (balance addr b+val) b) ∧
      next.state.loadSlot theoretical.slot=r.state.loadSlot theoretical.slot := by
  let t := model.core.table
  let inside := r.pushScope
  have fits := lt_of_le_of_lt allowed fit
  have valWord : val<R := by omega
  have check := guardRun (n+8) c inside (total b) val _ qty book.issued rfl fit allowed fields
  have bs := mintedBooks A r.state b addr val sep seen nonzero book fits
  obtain ⟨deb,run,_,storage⟩ := goRun n c inside addr val account qty valid nonzero valWord bs.1 bs.2.1 fields events
  refine ⟨deb.popScope,?_,bs.2.2.1.ofStorageEq storage,?_⟩
  · apply Inv32Hoist.block
    exact (seqStep _ _ _ _ _ _ _ check).trans ((seqStep _ _ _ _ _ _ [] run).trans
      (show Stmt.evalList (n+15) t c deb []=pure (.normal deb) by rw [Stmt.evalList]))
  · change deb.state.loadSlot theoretical.slot=r.state.loadSlot theoretical.slot
    simpa only [State.loadSlot,storage,beforeCharge] using! bs.2.2.2

#print axioms mintEffects
end Rep039.Mint
