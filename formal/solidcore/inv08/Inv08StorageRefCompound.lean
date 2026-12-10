import Inv08StorageRefResolution
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.RefCompound
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private theorem liftOk {α : Type} (value : α) : (liftM (Except.ok value : Except RevertData α) : SolI α)=pure value := rfl

theorem compound (c : Context) (r post : Runtime) (fuel old a v : Nat) (target rhs : Expr)
    (resolved : ResolvedLValue) (op : BinaryOp) (fits : v<R)
    (evaluated : rhs.evalFuel (fuel+1) c r=pure (.word a,r))
    (resolve : Expr.resolveLValueFuel (fuel+1) c r target=pure (resolved,r))
    (read : resolved.read c r=.ok (.word old))
    (applied : op.apply c.checked (.word old) (.word a)=.ok (.word v))
    (write : resolved.write c r (.word v)=.ok post) :
    (Expr.assignment (some op) (some (.uint 256)) target rhs).evalFuel (fuel+2) c r=pure (.word v,post) := by
  have cleanup (checked : Bool) : (ValueCleanup.uint 256).apply checked (.word v)=.ok (.word v) :=
    Inv32Guards.cleanupWord checked v fits
  rw [Expr.evalFuel,evaluated]
  simp only [liftOk,pb,resolve,read,applied,cleanup,write]

end Inv08.RefCompound
