import Inv08MainIntegralReads
import Inv32FloorFastPath
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainIntegral
open MainExpiry

def entry (base : Nat) (r : Runtime) (tm id : Nat) := r.withFrame
  [("schedule",scheduleRef base),("timestamp",.word tm),("expiredId",.word id),("_ret0",.word 0)]
def inside (base : Nat) (r : Runtime) (tm id : Nat) := (entry base r tm id).pushScope.pushScope
def bound (base : Nat) (r : Runtime) (tm id : Nat) := (inside base r tm id).declareLocal
  "expired" (.storageSlotRef (recordSlot base id) expiryLayout)
macro "integral_write" : tactic => `(tactic|
  simp [bound,inside,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    Runtime.withFrame,Runtime.pushScope,LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem rateFits (s : State) (base id : Nat) : recordRate s base id<R := by
  exact Nat.mod_lt _ (by decide)

set_option maxHeartbeats 800000 in
theorem execute (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (base tm id : Nat)
    (tf : tm<2^48) (idf : id<2^48)
    (ordered : recordRate r.state base id≤recordRate r.state base (latestAt r.state base))
    (fits : numerator r.state base tm id<R) :
    body.value.eval (n+3) t c (entry base r tm id)=
      pure (.returned (entry base r tm id) [.word (numerator r.state base tm id)]) := by
  let src := entry base r tm id
  let inner := inside base r tm id
  let next := bound base r tm id
  let result := numerator r.state base tm id
  have A := bindExpired n t c inner base id (lt_trans idf (by decide)) rfl rfl
  have E := atRefs c next base tm id (lt_trans tf (by decide)) rfl rfl rfl ordered (rateFits _ _ _) fits
  have R' := Inv32CompareValues.retOne n t c next value.value result (E _ (Nat.le_succ _))
  have main : (block [aliasExpired,ret value]).value.eval (n+2) t c src.pushScope=
      pure (.returned src.pushScope [.word result]) :=
    Inv32FloorFastPath.blockReturned _ _ _ _ _ _ _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
      (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ R'))
  have X := Inv32Assign.scalarCast (n+1) t c src.pushScope src.pushScope "timestamp" tm tm _ _ _ rfl
    (MainExpiry.local48 c _ "timestamp" tm tf rfl _ (Nat.le_succ _)) (by dsimp [src]; integral_write)
  have Y := Inv32Assign.scalarCast (n+1) t c src.pushScope src.pushScope "expiredId" id id _ _ _ rfl
    (MainExpiry.local48 c _ "expiredId" id idf rfl _ (Nat.le_succ _)) (by dsimp [src]; integral_write)
  have S : Stmt.eval (n+2) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32FloorFastPath.blockReturned _ _ _ _ _ _ _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ X).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Y).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ main)))))

#print axioms execute
end Inv08.MainIntegral
