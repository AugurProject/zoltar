import Uni04Digest
import Inv32CompareValues
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl

def hashWord (parent outcome : Nat) := Shared.norm (keccakWord (storageWordBytes parent++storageWordBytes outcome))

theorem digestDecl (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (parent outcome : Nat)
    (pl : r.lookupLocal? "universeId"=some (.word parent))
    (ol : r.lookupLocal? "outcomeIndex"=some (.word outcome)) :
    Stmt.eval (n+1) table c r (.varDecl (.fixedBytes 32) digest (some (hash pair).value))=
      pure (.normal (r.declareLocal digest (.fixedBytes 32 (hashWord parent outcome)))) := by
  rw [Stmt.eval]
  dsimp only
  rw [hashRead c r parent outcome pl ol]
  change (match Source.Ty.coerceValue? (.fixedBytes 32)
    (.fixedBytes 32 (keccakWord (storageWordBytes parent++storageWordBytes outcome))) with
    | some value => (pure (.normal (r.declareLocal digest value)) : SolI Result)
    | none => pure (.reverted r RevertData.typeMismatch))=_
  rw [fixedCoerce]
  rfl

theorem returnDigest (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (value : Nat)
    (localValue : r.lookupLocal? digest=some (.fixedBytes 32 value)) :
    Stmt.eval (n+1) table c r (.returnValues [answer.value])=pure (.returned r [.word (value%2^248)]) := by
  apply Inv32CompareValues.retOne
  exact answerRead c r value localValue

theorem cleanup248 (checked : Bool) (value : Nat) (fit : value<2^248) :
    uintCleanup? checked 248 (.word value)=.ok (.word value) := by
  have normal : Shared.norm value=value := Nat.mod_eq_of_lt (lt_trans fit (by decide))
  norm_num at fit
  simp [uintCleanup?,uintCast?,Source.Value.forceAbiLazy,Source.Value.asStorageWord?,normal,
    Nat.not_le_of_gt fit,Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]

theorem read248 (c : Context) (r : Runtime) (name : String) (value : Nat) (fit : value<2^248)
    (localValue : r.lookupLocal? name=some (.word value)) :
    Source.Expr.eval c r (u248 name).value=pure (.word value,r) := by
  change Source.Expr.evalFuel 3 c r (.castOp .uintCleanup 248 (.var name))=_
  rw [Source.Expr.evalFuel,Inv32Guards.readWord 1 c r name value localValue]
  simp only [Bind.bind,ib]
  change (do
    let v ← liftM (uintCleanup? c.checked 248 (.word value))
    pure (v,r) : SolI (Source.Value×Runtime))=_
  rw [cleanup248 c.checked value fit]
  rfl

end Uni04
