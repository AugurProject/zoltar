import Inv08MainIntegralValue
import Inv08MainIntegralStorage
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainIntegral
open MainExpiry
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

def numerator (s : State) (base tm id : Nat) :=
  (recordRate s base (latestAt s base)-recordRate s base id)*tm+recordWeight s base id

theorem atRefs (c : Context) (r : Runtime) (base tm id : Nat) (tf : tm<R)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (expired : r.lookupLocal? "expired"=some (.storageSlotRef (recordSlot base id) expiryLayout))
    (time : r.lookupLocal? "timestamp"=some (.word tm))
    (ordered : recordRate r.state base id≤recordRate r.state base (latestAt r.state base))
    (rateFit : recordRate r.state base (latestAt r.state base)<R)
    (fits : numerator r.state base tm id<R) :
    Inv40.Reads c r value.value (numerator r.state base tm id) := by
  have latest := readMember c r base 1 _ (by decide) pointer (loadLatest c r base)
  have live := RefReads.mappedMember c r "schedule" base scheduleLayout (memberP 1).value
    (latestAt r.state base) 1 _ (by decide) pointer latest
    (loadRate c r base _ (lt_trans (fieldFits _ _).1 (by decide)))
  have old := RefReads.member c r "expired" (recordSlot base id) expiryLayout 1 _ (by decide) expired (loadRateRef c r base id)
  have weight := RefReads.member c r "expired" (recordSlot base id) expiryLayout 2 _ (by decide) expired (loadWeightRef c r base id)
  exact evaluate c r _ _ _ tm ordered rateFit tf fits live old weight time

theorem bindExpired (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (base id : Nat) (idf : id<R)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localId : r.lookupLocal? "expiredId"=some (.word id)) :
    Stmt.eval (n+1) t c r aliasExpired.value=
      pure (.normal (r.declareLocal "expired" (.storageSlotRef (recordSlot base id) expiryLayout))) := by
  have look : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  have args : Expr.evalList c r [.word 5,.var "expiredId"]=pure ([.word 5,.word id],r) := by
    change Expr.evalListFuel 3 c r [.word 5,.var "expiredId"]=_
    rw [Expr.evalListFuel,Expr.evalFuel]
    simp only [pb]
    rw [Expr.evalListFuel,Inv32Guards.readWord _ _ _ _ _ localId]
    simp only [pb]
    rw [Expr.evalListFuel]
    rfl
  change Stmt.eval _ _ _ _ (.storageAliasFromPath "expired" "schedule" [.word 5,.var "expiredId"])=_
  rw [Stmt.eval]
  dsimp only
  rw [look,args]
  change (match r.bindStorageRef c (.slot base scheduleLayout) [.word 5,.word id] with
    | .ok ref => (pure (.normal (r.declareLocal "expired" ref)) : SolI Result)
    | .error err => pure (.reverted r err)) = _
  rw [bindRecord c r base id idf]

end Inv08.MainIntegral
