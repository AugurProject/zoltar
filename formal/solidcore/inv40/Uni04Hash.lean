import Uni04Shapes
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04

private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl

theorem encodeRead (c : Context) (r : Runtime) (parent outcome : Nat)
    (pl : r.lookupLocal? "universeId"=some (.word parent))
    (ol : r.lookupLocal? "outcomeIndex"=some (.word outcome)) :
    Source.Expr.evalFuel 7 c r pair.value=
      pure (.bytes (storageWordBytes parent++storageWordBytes outcome),r) := by
  have p := Inv32Guards.readWord 4 c r "universeId" parent pl
  have o := Inv32Guards.readWord 3 c r "outcomeIndex" outcome ol
  have args : Source.Expr.evalListFuel 6 c r [.var "universeId",.var "outcomeIndex"]=
      pure ([.word parent,.word outcome],r) := by
    rw [Source.Expr.evalListFuel,p]
    simp only [Bind.bind,ib]
    rw [Source.Expr.evalListFuel,o]
    simp only [Bind.bind,ib]
    rw [Source.Expr.evalListFuel]
    rfl
  change Source.Expr.evalFuel 7 c r (.encode .plain none [] [.uint256,.uint256]
    [.var "universeId",.var "outcomeIndex"])=_
  rw [Source.Expr.evalFuel,args]
  simp only [Bind.bind,ib]
  have materialized : r.materializeForValueUseList c [.word parent,.word outcome]=.ok [.word parent,.word outcome] := by
    simp [Runtime.materializeForValueUseList,Runtime.materializeForValueUse,Runtime.materializeForValueUseFuel,Bind.bind,Except.bind]
  rw [materialized]
  change (match abiEncodeValues? [.uint256,.uint256] [.word parent,.word outcome] with
    | some bytes => (pure (.bytes bytes,r) : SolI (Source.Value×Runtime))
    | none => throw (SolidityFailure.revert RevertData.typeMismatch))=_
  rw [abiPair]

theorem hashRead (c : Context) (r : Runtime) (parent outcome : Nat)
    (pl : r.lookupLocal? "universeId"=some (.word parent))
    (ol : r.lookupLocal? "outcomeIndex"=some (.word outcome)) :
    Source.Expr.eval c r (hash pair).value=
      pure (.fixedBytes 32 (keccakWord (storageWordBytes parent++storageWordBytes outcome)),r) := by
  change Source.Expr.evalFuel 8 c r (.keccak256 pair.value)=_
  rw [Source.Expr.evalFuel,encodeRead c r parent outcome pl ol]
  simp only [Bind.bind,ib]
  have materialized : r.materializeForValueUse c (.bytes (storageWordBytes parent++storageWordBytes outcome))=
      .ok (.bytes (storageWordBytes parent++storageWordBytes outcome)) := by
    simp [Runtime.materializeForValueUse,Runtime.materializeForValueUseFuel]
  rw [materialized]
  change (pure (.fixedBytes 32 (keccakWord ((storageWordBytes parent++storageWordBytes outcome).map normByte)),r) :
    SolI (Source.Value×Runtime))=_
  rw [normalizePair]

end Uni04
