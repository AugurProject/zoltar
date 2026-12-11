import Uni04Hash
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl

theorem normalIdem (value : Nat) : Shared.norm (Shared.norm value)=Shared.norm value := by
  unfold Shared.norm
  exact Nat.mod_mod _ _

theorem normalFits (value : Nat) : Shared.norm value<2^256 := by
  change value%2^256<2^256
  exact Nat.mod_lt _ (by decide)

theorem normalTrunc (value : Nat) : Shared.norm value%2^248=value%2^248 := by
  change (value%2^256)%2^248=value%2^248
  exact Nat.mod_mod_of_dvd _ (Nat.pow_dvd_pow 2 (by decide : 248≤256))

theorem cast256Fixed (value : Nat) : uintCast? 256 (.fixedBytes 32 value)=.ok (.word (Shared.norm value)) := by
  change (Except.ok (.word (Shared.norm (Shared.norm value)%2^256)) : Except RevertData Source.Value)=_
  rw [normalIdem,Nat.mod_eq_of_lt (normalFits value)]

theorem cast248Word (value : Nat) : uintCast? 248 (.word value)=.ok (.word (value%2^248)) := by
  change (Except.ok (.word (Shared.norm (Shared.norm value)%2^248)) : Except RevertData Source.Value)=_
  rw [normalIdem,normalTrunc]

theorem fixedCoerce (value : Nat) :
    Source.Ty.coerceValue? (.fixedBytes 32) (.fixedBytes 32 value)=some (.fixedBytes 32 (Shared.norm value)) := by
  simp [Source.Ty.coerceValue?,normWord]

theorem fixedRead (n : Nat) (c : Context) (r : Runtime) (value : Nat)
    (localValue : r.lookupLocal? digest=some (.fixedBytes 32 value)) :
    Source.Expr.evalFuel (n+1) c r (.var digest)=pure (.fixedBytes 32 value,r) := by
  have noStorage : r.lookupStorageBase? digest=none := by simp [Runtime.lookupStorageBase?,localValue]
  rw [Source.Expr.evalFuel,noStorage,localValue]
  rfl

def answer := cast 248 (Inv03.Bodies.clean (cast 256 (Inv03.Bodies.varP digest)))

theorem answerFuel (n : Nat) (c : Context) (r : Runtime) (value : Nat)
    (localValue : r.lookupLocal? digest=some (.fixedBytes 32 value)) :
    Source.Expr.evalFuel (n+4) c r answer.value=pure (.word (value%2^248),r) := by
  have first : Source.Expr.evalFuel (n+2) c r (.castOp .uintCast 256 (.var digest))=
      pure (.word (Shared.norm value),r) := by
    rw [Source.Expr.evalFuel,fixedRead n c r value localValue]
    simp only [Bind.bind,ib]
    change (do
      let v ← liftM (uintCast? 256 (.fixedBytes 32 value))
      pure (v,r) : SolI (Source.Value×Runtime))=_
    rw [cast256Fixed]
    rfl
  have middle := Inv32Guards.clean (n+2) c r (.castOp .uintCast 256 (.var digest))
    (Shared.norm value) (normalFits value) first
  change Source.Expr.evalFuel (n+4) c r (.castOp .uintCast 248 (.castOp .uintCleanup 256
    (.castOp .uintCast 256 (.var digest))))=_
  rw [Source.Expr.evalFuel,middle]
  simp only [Bind.bind,ib]
  change (do
    let v ← liftM (uintCast? 248 (.word (Shared.norm value)))
    pure (v,r) : SolI (Source.Value×Runtime))=_
  rw [cast248Word,normalTrunc]
  rfl

theorem answerRead (c : Context) (r : Runtime) (value : Nat)
    (localValue : r.lookupLocal? digest=some (.fixedBytes 32 value)) :
    Source.Expr.eval c r answer.value=pure (.word (value%2^248),r) := answerFuel 1 c r value localValue

end Uni04
