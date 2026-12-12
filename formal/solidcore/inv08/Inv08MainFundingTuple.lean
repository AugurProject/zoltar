import Inv08MainFundingRecord
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

theorem storeTuple (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (base amount tm : Nat) (previous : Record)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base)) (mem : Snapshot r previous)
    (amountHere : r.lookupLocal? "ethAmount"=some (.word amount))
    (endHere : r.lookupLocal? "end"=some (.word tm)) (endFit : tm<2^48)
    (rateFit : previous.rate+amount<R) (weightFit : previous.weight+amount*tm<R) :
    Stmt.eval (n+1) table c r store.value=
      pure (.normal {r with state:=(install r.state (recordSlot base (latestAt r.state base))
        (addedRecord previous amount tm))}) := by
  let target := LValue.index (.index (.var "schedule") (.word 5)) (Expiry.clean48 (memberP 1)).value
  have lookup : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  have rhs := tupleRhs c r previous amount tm mem amountHere endHere endFit rateFit weightFit
  have res : target.resolveWithRuntime c r=
      pure (.storageSlotPath base scheduleLayout [.word 5,.word (latestAt r.state base)],r) :=
    previousResolve 4 c r base pointer
  change Stmt.eval (n+1) table c r (.assign target (.tuple recordItems.value))=_
  rw [Stmt.eval]
  dsimp only
  simp only [target,LValue.wantsMemoryRefRhs,LValue.toExpr,Expr.hasStorageRoot,Expr.hasStorageRefRoot,
    lookup,Option.isSome_some,Bool.or_true,Bool.not_true,Bool.false_eq_true,ite_false,rhs]
  change (do match ← (target.resolveWithRuntime c r).caught with
    | .ok (place,rt) => match place.write c rt (.tuple (addedRecord previous amount tm).words) with
      | .ok updated => pure (Result.normal updated)
      | .error error => pure (Result.reverted r error)
    | .error error => pure (Result.reverted r error))=_
  rw [res]
  change (match (ResolvedLValue.storageSlotPath base scheduleLayout [.word 5,.word (latestAt r.state base)]).write c r
      (.tuple (addedRecord previous amount tm).words) with
    | .ok updated => (pure (.normal updated) : SolI Result)
    | .error error => pure (.reverted r error))=_
  rw [storeRecord c r base (latestAt r.state base) (lt_trans (fieldFits _ _).1 (by decide))]

end Inv08.MainFunding
