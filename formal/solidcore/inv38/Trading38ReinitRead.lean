import Trading38ReinitField
import Inv32Eval
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
def flagValue (s : State) : Nat :=
  if Shared.norm (s.loadFieldWord flagField) % 256 == 0 then 0 else 1

theorem readFlag (c : Context) (r : Runtime) (layout : FlagLayout c) :
    r.loadStorageField c "entered"=.ok (.word (flagValue r.state)) := by
  unfold Runtime.loadStorageField
  rw [layout]
  rfl

theorem flagExpr (n : Nat) (c : Context) (r : Runtime) (layout : FlagLayout c) :
    SolidCore.Solidity.Source.Expr.evalFuel (n+1) c r (.storageRead .ref "entered" [])=
      pure (.word (flagValue r.state),r) := by
  rw [SolidCore.Solidity.Source.Expr.evalFuel]
  change (do let v ← liftM (r.loadStorageField c "entered");pure (v,r))=_
  rw [readFlag c r layout]
  rfl

theorem flagIsBoolean (s : State) : flagValue s=0 ∨ flagValue s=1 := by
  unfold flagValue
  split <;> simp
end Trading38.Reinit
