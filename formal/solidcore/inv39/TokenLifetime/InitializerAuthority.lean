import CapPrefix
import Inv39Denial

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Init Inv39.Init.Marker Inv39.Init.Marker.Prefix Inv39.InitializerCap
namespace Inv39.TokenLifetime

set_option maxHeartbeats 4000000

private theorem keyCleanup (checked : Bool) (key : Nat) (fit : key < 2^248) :
    uintCleanup? checked 248 (.word key) = .ok (.word key) := by
  have norm : Shared.norm key = key := Nat.mod_eq_of_lt (lt_trans fit (by decide : 2^248 < R))
  norm_num at fit
  simp [uintCleanup?,uintCast?,Value.forceAbiLazy,Value.asStorageWord?,norm,
    Nat.not_le_of_gt fit,Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]

private theorem bodyEntry (s post : State) (sender self uid cap rep : Nat) (out : List Source.Value)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
      (Child.callContext sender self) s [.word uid,.word cap,.word rep]=some (.returned post out)) :
    let c := Child.callContext sender self
    let r := (CheckedWordCall.initial c s).withFrame [("universeId_",.word uid),("totalTheoreticalSupplyAttoRep_",.word cap),("repNumber_",.word rep)]
    ∃ (f : FunctionDef) (res : Result),
      (Source.Stmt.eval 50000 model.core.table c r initializeBody).runWith []=.ok res ∧
      f.callBodyResult s res=.returned post out := by
  intro c r
  obtain ⟨f,found,ps,rs,body⟩ := initializeBinding
  have frame : f.initialFrame? [.word uid,.word cap,.word rep]=some [("universeId_",.word uid),("totalTheoreticalSupplyAttoRep_",.word cap),("repNumber_",.word rep)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs];simp [params,BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?]
  have accepts : f.acceptsValue c.value := by simp [c,Child.callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  have start : f.evalBodyEntry 50000 model.core.table c s [.word uid,.word cap,.word rep]=some (Source.Stmt.eval 50000 model.core.table c r f.body) := by
    unfold FunctionDef.evalBodyEntry;rw [ite_eq_left accepts,frame];rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext? at run
  rw [Child.resolve _ _ _ _ _ found frame] at run
  change f.call? 50000 model.core.table c s [.word uid,.word cap,.word rep]=_ at run
  unfold FunctionDef.call? FunctionDef.call at run
  rw [start] at run
  have evalMap : (Functor.map (f.callBodyResult s) (Source.Stmt.eval 50000 model.core.table c r f.body)).runWith [] =
      ((Source.Stmt.eval 50000 model.core.table c r f.body).runWith [] >>= fun v => .ok (f.callBodyResult s v)) :=
    Fold.bindRun [] _ (fun v => pure (f.callBodyResult s v))
  cases step : SolI.runWith [] (Source.Stmt.eval 50000 model.core.table c r f.body) with
  | error err =>
    simp [evalMap,step,Bind.bind,Except.bind,Option.bind] at run
  | ok res =>
    refine ⟨f,res,body ▸ step,?_⟩
    simpa [evalMap,step,Bind.bind,Except.bind,Option.bind] using run

/-- Invert the checked initializer prefix through the immutable-owner guard.
The initializer body binding and the prefix inversion tools are shared with
the factory installation proof. -/
theorem successfulInitializerCaller (before post : State) (sender self key cap number owner : Nat)
    (out : List Source.Value) (keyFit : key < 2^248) (senderFit : sender < R) (ownerFit : owner < R)
    (stored : before.immutable? "zoltar" = some (.word owner))
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
      (Child.callContext sender self) before [.word key,.word cap,.word number] = some (.returned post out)) :
    sender = owner := by
  let c := Child.callContext sender self
  let raw := (CheckedWordCall.initial c before).withFrame (entryFrame key cap number) |>.pushScope
  let one := (CheckedWordCall.initial c before).withFrame (entryFrame key (Shared.norm cap) number) |>.pushScope
  let clean := (CheckedWordCall.initial c before).withFrame
    (entryFrame key (Shared.norm cap) (Shared.norm number)) |>.pushScope
  obtain ⟨f,res,bodyRun,abi⟩ := bodyEntry before post sender self key cap number out run
  obtain ⟨outer,inside,resEq⟩ := blockExecution 49999 _ _ _ _ _ bodyRun
  have nonrev := popNotReverted outer (resEq ▸ abiNotReverted f before post res out abi)
  have keyStep : Stmt.eval 49999 model.core.table c raw (Repeat.cleanup 248 "universeId_") = pure (.normal raw) :=
    Inv32Assign.scalarCast 49998 _ _ _ _ _ key key _ _ _ rfl
      (wordCast _ _ _ _ _ _ rfl (keyCleanup _ _ keyFit)) (by
        simp [raw, Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.withFrame, Runtime.pushScope,
          LocalEnv.lookup?, Source.Frame.lookup?, LocalEnv.assign?, Source.Frame.assign?, entryFrame,
          Value.coerceLike?])
  have capStep : Stmt.eval 49999 model.core.table c raw (Repeat.cleanup 256 "totalTheoreticalSupplyAttoRep_") =
      pure (.normal one) :=
    Inv32Assign.scalarCast 49998 _ _ _ _ _ cap (Shared.norm cap) _ _ _ rfl
      (wordCast _ _ _ _ _ _ rfl (cleanupWord _ _)) (by
        simp [raw, one, Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.withFrame, Runtime.pushScope,
          LocalEnv.lookup?, Source.Frame.lookup?, LocalEnv.assign?, Source.Frame.assign?, entryFrame,
          Value.coerceLike?])
  have repStep : Stmt.eval 49999 model.core.table c one (Repeat.cleanup 256 "repNumber_") =
      pure (.normal clean) := cleanupExec _ _ _ _ _ rfl (by
        simp [one, clean, Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.withFrame, Runtime.pushScope,
          LocalEnv.lookup?, Source.Frame.lookup?, LocalEnv.assign?, Source.Frame.assign?, entryFrame,
          Value.coerceLike?])
  have rest := ActualSuffix.advance _ _ _ _ _ _ _ keyStep inside
  have rest := ActualSuffix.advance _ _ _ _ _ _ _ capStep rest
  have rest := ActualSuffix.advance _ _ _ _ _ _ _ repStep rest
  have groupRun := singletonExecution _ _ _ _ _ _ rest
  obtain ⟨group,groupRun,outerEq⟩ := blockExecution 49998 _ _ _ _ _ groupRun
  have groupNR := popNotReverted group (outerEq ▸ nonrev)
  have modifierRun := singletonExecution _ _ _ _ _ _ groupRun
  obtain ⟨modifier,modifierRun,groupEq⟩ := blockExecution 49997 _ _ _ _ _ modifierRun
  have modifierNR := popNotReverted modifier (groupEq ▸ groupNR)
  have authRead : Frame.ReadOnly (.binary .eq .caller (.immutable "zoltar")) := reads _ (by decide)
  obtain ⟨guard, _⟩ := requireHead 49996 _ _ _ _ _ _ _ authRead modifierRun modifierNR
  by_contra foreign
  have denied := Inv39.notAuthorized c model.core.table clean.pushScope.pushScope 49996
    rfl senderFit owner ownerFit foreign stored
  change (Stmt.eval 49997 model.core.table c clean.pushScope.pushScope authorityGuard).runWith [] = _ at guard
  rw [denied] at guard
  change Except.ok (Result.reverted _ _) = Except.ok (Result.normal _) at guard
  cases guard

end Inv39.TokenLifetime
