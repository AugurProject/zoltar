import Rep039BurnEventLayout
import Inv39EventEffect
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Burn
open Inv39
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

def lastExpr : Source.Expr := .storageRead .load theoretical.name []
def eventArgs : List Source.Expr := [.var "account",.var "valueAttoRep",lastExpr]
def eventValues (s : State) (addr val : Nat) : List Source.Value := [.word addr,.word val,.word (WordField.stored s theoretical)]

theorem lastRead (c : Context) (r : Runtime) (fuel : Nat) (fields : c.storageFields=model.core.context.storageFields) :
    lastExpr.evalFuel (fuel+2) c r=pure (.word (WordField.stored r.state theoretical),r) := by
  have found : c.storageField? theoretical.name=some theoretical.field := by
    change c.storageFields.find? _=_
    rw [fields]
    exact Inv39.layout.2
  have load : r.loadStorageField c theoretical.name=.ok (.word (WordField.stored r.state theoretical)) := by
    unfold Runtime.loadStorageField
    rw [found]
    rfl
  have empty : Expr.evalListFuel (fuel+1) c r []=pure ([],r) := by rw [Expr.evalListFuel]
  rw [lastExpr,Expr.evalFuel]
  simp only [empty,pb,found]
  change (do let value ← liftM (r.loadStorageField c theoretical.name)
             pure (value,r) : SolI (Source.Value × Runtime))=_
  rw [load]
  rfl

theorem eventArgsRead (c : Context) (r : Runtime) (addr val : Nat) (fields : c.storageFields=model.core.context.storageFields)
    (account : r.lookupLocal? "account"=some (.word addr)) (qty : r.lookupLocal? "valueAttoRep"=some (.word val)) :
    Expr.evalList c r eventArgs=pure (eventValues r.state addr val,r) := by
  change Expr.evalListFuel 8 c r [.var "account",.var "valueAttoRep",lastExpr]=_
  simp only [Expr.evalListFuel,Inv32Guards.readWord _ _ _ _ _ account,Inv32Guards.readWord _ _ _ _ _ qty,
    lastRead _ _ _ fields,pb,eventValues]

#print axioms eventArgsRead
end Rep039.Burn
