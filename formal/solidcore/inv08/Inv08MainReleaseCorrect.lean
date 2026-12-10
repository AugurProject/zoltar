import Inv08MainReleaseCall
import Inv08MainReleaseEffects
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

/-- The actual current helper call implements the schedule accounting transition. -/
theorem correct (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (scheduleArg timeArg : String) (targets : List String)
    (pointer : r.lookupLocal? scheduleArg=some (scheduleRef base))
    (time : r.lookupLocal? timeArg=some (.word tm))
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state base tm) :
    Stmt.eval (n+69) model.core.table c r (.internalCall targets key [.var scheduleArg,.var timeArg])=
      internalCallAssign (afterCall r base tm) targets [.word (payout r.state base tm)] ∧
    cursorAt (afterCall r base tm).state base=cursorAt r.state base+payout r.state base tm*durationAt r.state base ∧
    outstandingAt (afterCall r base tm).state base=outstandingAt r.state base-payout r.state base tm ∧
    durationAt (afterCall r base tm).state base=durationAt r.state base ∧
    latestAt (afterCall r base tm).state base=latestAt r.state base ∧
    settledAt (afterCall r base tm).state base=q r.state base tm :=
  ⟨call n c r base tm scheduleArg timeArg targets pointer time fields h,accounting r.state base tm h⟩

#print axioms correct
end Inv08.MainRelease
