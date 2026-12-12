import Inv45MainScalarText
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainScalar
open Bytes

def entry (r : Runtime) (k uid n : Nat) (lo hi : Int) (ret : Value) := r.withFrame [
  ("payout",.word k),("unit",.memoryRef uid),("numTicks",.word n),("minValue",.int (Signed.word lo)),
  ("maxValue",.int (Signed.word hi)),("_ret0",ret)]

private theorem appendNormal (n : Nat) (t : FunctionTable) (c : Context)
    (head tail : List Source.Stmt) (r next : Runtime)
    (run : Stmt.evalList n t c r head = pure (.normal next)) :
    Stmt.evalList n t c r (head ++ tail) = Stmt.evalList n t c next tail := by
  induction head generalizing r with
  | nil =>
    rw [Stmt.evalList] at run
    cases run
    rfl
  | cons s rest ih =>
    simp only [List.cons_append, Stmt.evalList] at run ⊢
    cases h : Stmt.eval n t c r s with
    | done out =>
      cases out with
      | error e => rw [h] at run; cases run
      | ok v =>
        rw [h] at run
        cases v <;> first | exact ih _ run | cases run
    | request _ _ => rw [h] at run; cases run

theorem runData (fuel : Nat) (c : Context) (r : Runtime) (uid retId n k : Nat) (lo hi : Int) (unit : List Nat)
    (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi) (N : n<2^120) (pos : 0<n) (valid : k≤n)
    (str : r.loadMemory? uid=some (.bytes unit)) (bound : uid<r.nextMemory)
    (len : unit.length<R) (sane : ∀ch∈unit,ch<256) (cap : c.memoryAllocationLimit?=none) :
    let d := (hi-lo).toNat
    ∃after id, Retains r after ∧ id<after.nextMemory ∧ after.loadMemory? id=some (.bytes (Text.label (Scale.display lo d n k) unit n (Scale.tag d n k))) ∧
      Stmt.evalList (fuel+100) model.core.table c (entry r k uid n lo hi (.memoryRef retId)).pushScope.pushScope
        ((MainNumeric.prefixSteps++textSteps).map Pattern.value)=pure (.returned after [.memoryRef id]) := by
  let t := model.core.table
  let s := (entry r k uid n lo hi (.memoryRef retId)).pushScope.pushScope
  let d := (hi-lo).toNat
  let value := Scale.display lo d n k
  let f := MainNumeric.numericResult s lo hi n k
  have NW : n<R := lt_trans N (by decide)
  have K : k<R := lt_of_le_of_lt valid NW
  have D : d<R := (Scale.distance lo hi L H rise).2.1
  have V := (Scale.bounds lo hi n k L H rise pos valid).2
  have numeric :=  MainNumeric.prefixRun (fuel+97) t c s lo hi n k L H rise N pos valid rfl rfl rfl rfl
  have readU : f.lookupLocal? "unit"=some (.memoryRef uid) := by rfl
  have stable : f.state=r.state ∧ f.nextMemory=r.nextMemory ∧ f.memory=r.memory := ⟨rfl,rfl,rfl⟩
  have readScalar : f.lookupLocal? "scalarValue"=some (.int (Signed.word value)) := by
    exact lookupHere _ _ _
  have readPay : f.lookupLocal? "payout"=some (.word k) := by rfl
  have readDelta : f.lookupLocal? "diffU"=some (.word d) := by rfl
  have readTicks : f.lookupLocal? "numTicks"=some (.word n) := by rfl
  have readProduct : f.lookupLocal? "remainderProduct"=some (.word (MainNumeric.product d n k)) := by rfl
  have P : MainNumeric.product d n k<R := lt_trans (MainNumeric.bounds d n k D N pos valid).1 (by decide)
  obtain ⟨after,id,keep,bound,cell,run⟩ := textRun fuel c f value k d n uid unit V K D NW pos len sane
    ⟨readU,str⟩ bound readScalar readPay readDelta readTicks P readProduct cap
  refine ⟨after,id,⟨keep.state,keep.next,keep.memory⟩,bound,cell,?_⟩
  rw [List.map_append]
  exact (appendNormal _ _ _ _ _ _ _ numeric).trans run
end Inv45.MainScalar
