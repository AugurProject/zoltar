import Inv08MainFundingStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainFunding
open MainExpiry MainPreview

theorem durationFits (state : State) (base : Nat) : durationAt state base<2^48 := by
  change Shared.norm (Shared.norm (state.loadSlot (memberSlot base 0))/2^0%2^48)<2^48
  have bound := Nat.mod_lt (Shared.norm (state.loadSlot (memberSlot base 0))/2^0) (by decide : 0<2^48)
  rwa [show Shared.norm (Shared.norm (state.loadSlot (memberSlot base 0))/2^0%2^48)=
    Shared.norm (state.loadSlot (memberSlot base 0))/2^0%2^48 from Nat.mod_eq_of_lt (lt_trans bound (by decide))]

theorem maxReads (c : Context) (r : Runtime) (bits : Nat) (width : bits≤256) :
    Inv40.Reads c r (maximum bits).value (2^bits-1) := by
  have bound : 2^bits-1<R := lt_of_lt_of_le (by have := Nat.two_pow_pos bits;omega)
    (Nat.pow_le_pow_right (by decide) width)
  have read := ReleaseQuote.readClean
    (MainClone.castBits (MainClone.literal c r _ bound) 256 (by decide) (by decide) bound) bound
  exact MainClone.yes (MainClone.literal c r 1 (by decide)) read

theorem durationRead (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base)) :
    Inv40.Reads c r (memberP 0).value (durationAt r.state base) :=
  RefReads.member c r "schedule" base scheduleLayout 0 _ (by decide) pointer (loadDuration c r base)

theorem outstandingRead (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base)) :
    Inv40.Reads c r (memberP 3).value (MainRelease.outstandingAt r.state base) :=
  RefReads.member c r "schedule" base scheduleLayout 3 _ (by decide) pointer (MainRelease.loadOutstanding c r base)

theorem requireHolds (n : Nat) (c : Context) (r : Runtime) (test : Source.Expr) (message : String)
    (read : Inv40.Reads c r test 1) :
    Stmt.eval (n+1) model.core.table c r (.requireStmt test (some message))=pure (.normal r) :=
  Inv32QuoteGuard.requireEval n _ _ _ _ true message (read _ (Nat.le_succ _))

theorem timeOK (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (atTime : clockWord c=throughAt r.state) :
    Stmt.eval (n+1) model.core.table c r timeGuard.value=pure (.normal r) := by
  have left := ReleaseQuote.readClean (throughRead c r fields) (MainCheckpoint.throughWordFits r.state)
  have right := ReleaseQuote.readClean (MainCheckpoint.clockRead c r) (MainCheckpoint.clockWordFits c)
  change MainCheckpoint.clockWord c=throughAt r.state at atTime
  rw [atTime] at right
  have condition := ReleaseQuote.binary left right .eq (by intro h;cases h) (by intro h;cases h)
    (Inv32WideGuards.eqWord c.checked _ _ (MainCheckpoint.throughWordFits _) (MainCheckpoint.throughWordFits _))
  simp only at condition
  exact requireHolds n c r _ "Checkpoint fees before funding" condition

theorem amountOK (n : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (fit : amount<R) (positive : 0<amount) (found : r.lookupLocal? "ethAmount"=some (.word amount)) :
    Stmt.eval (n+1) model.core.table c r amountGuard.value=pure (.normal r) := by
  have word := ReleaseQuote.readClean (localReads c r "ethAmount" amount found) fit
  exact requireHolds n c r _ "Empty fee stream"
    (ReleaseQuote.binary word (MainClone.literal c r 0 (by decide)) .ne
      (by intro h;cases h) (by intro h;cases h) (MainInitialize.nonzeroWord c.checked amount fit positive))

theorem budgetOK (n : Nat) (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (cap : MainRelease.outstandingAt r.state base<2^128) :
    Stmt.eval (n+1) model.core.table c r budget.value=pure (.normal r) := by
  have bound : MainRelease.outstandingAt r.state base≤2^128-1 := Nat.le_pred_of_lt cap
  have condition := ReleaseQuote.binary
    (ReleaseQuote.readClean (outstandingRead c r base pointer) (MainRelease.outstandingWord _ _))
    (maxReads c r 128 (by decide)) .le (by intro h;cases h) (by intro h;cases h)
    (Inv32WideGuards.leWord _ _ (MainRelease.outstandingWord _ _) (by decide))
  simp only [ite_eq_left bound] at condition
  exact requireHolds n c r _ "Fee budget exceeds token domain" condition

theorem endOK (n : Nat) (c : Context) (r : Runtime) (base : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (endFit : throughAt r.state+durationAt r.state base<2^48) :
    Stmt.eval (n+1) model.core.table c r endGuard.value=pure (.normal r) := by
  let tm := throughAt r.state
  let d := durationAt r.state base
  have total : tm+d<R := lt_trans endFit (by decide)
  have tWord := MainCheckpoint.throughWordFits r.state
  have dWord : d<R := lt_trans (durationFits r.state base) (by decide)
  have left := ReleaseQuote.readClean
    (MainClone.castBits (throughRead c r fields) 256 (by decide) (by decide) tWord) tWord
  have right := ReleaseQuote.readClean (durationRead c r base pointer) dWord
  have sum := MainClone.double (ReleaseQuote.binary left right .add
    (by intro h;cases h) (by intro h;cases h) (Inv40.addWords c.checked tm d total)) total
  have bound : tm+d≤2^48-1 := Nat.le_pred_of_lt endFit
  have condition := ReleaseQuote.binary sum (maxReads c r 48 (by decide)) .le
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.leWord _ _ total (by decide))
  simp only [ite_eq_left bound] at condition
  exact requireHolds n c r _ "Invalid fee duration" condition

theorem endingRead (c : Context) (r : Runtime) (base : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (endFit : throughAt r.state+durationAt r.state base<2^48) :
    Inv40.Reads c r (Expiry.twice (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_add
      (Expiry.clean48 (refField "releasedThrough")) (Expiry.clean48 (memberP 0)))).value
      (throughAt r.state+durationAt r.state base) := by
  have sum := ReleaseQuote.binary (MainExpiry.cleaned (throughRead c r fields) (MainCheckpoint.throughFits _))
    (MainExpiry.cleaned (durationRead c r base pointer) (durationFits _ _)) .add
    (by intro h;cases h) (by intro h;cases h)
    (Inv40.addWords c.checked _ _ (lt_trans endFit (by decide)))
  exact MainExpiry.cleaned (MainExpiry.cleaned sum endFit) endFit

end Inv08.MainFunding
