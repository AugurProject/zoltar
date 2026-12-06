import CapBinding
import Inv39MarkerPrefixTools
import CheckedWordCall

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Init Inv39.Init.Marker Inv39.Init.Marker.Prefix
namespace Inv39.InitializerCap

set_option maxHeartbeats 4000000

theorem wordCast (c : Context) (r : Runtime) (label : String) (bits v w : Nat)
    (read : r.lookupLocal? label = some (.word v))
    (conv : uintCleanup? c.checked bits (.word v) = .ok (.word w)) :
    (Source.Expr.castOp .uintCleanup bits (.var label)).eval c r = pure (.word w, r) := by
  change Source.Expr.evalFuel 3 c r _ = _
  rw [Source.Expr.evalFuel, Inv32Guards.readWord _ _ _ _ _ read]
  change ((liftM (uintCleanup? c.checked bits (.word v)) : SolI Source.Value) >>= fun x => pure (x,r)) = _
  rw [conv]
  rfl

theorem scalarStoreRun (n : Nat) (c : Context) (r next : Runtime) (label : String) (bits : Nat) (arg : Source.Expr)
    (value : Nat) (read : (Source.Expr.castOp .uintCleanup bits arg).eval c r = pure (.word value, r))
    (write : (ResolvedLValue.storageField label).write c r (.word value) = .ok next) :
    Stmt.eval (n+1) model.core.table c r (.assign (.storage label) (.castOp .uintCleanup bits arg)) = pure (.normal next) := by
  rw [Stmt.eval]
  dsimp only
  simp only [LValue.wantsMemoryRefRhs, Bool.false_eq_true, ite_false, read,
    ActualSuffix.caughtValue, Inv08.Authority.bindPure]
  have resolved : (LValue.storage label).resolveWithRuntime c r = pure (.storageField label,r) := rfl
  change (do
    match ← ((LValue.storage label).resolveWithRuntime c r).caught with
    | .ok (target,mid) => match target.write c mid (.word value) with
      | .ok updated => pure (Result.normal updated)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err)) = _
  rw [resolved]
  change (match (ResolvedLValue.storageField label).write c r (.word value) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (Result.reverted r err)) = _
  rw [write]

private theorem keyCleanup (checked : Bool) (key : Nat) (fit : key < 2^248) :
    uintCleanup? checked 248 (.word key) = .ok (.word key) := by
  have norm : Shared.norm key = key := Nat.mod_eq_of_lt (lt_trans fit (by decide : 2^248 < R))
  norm_num at fit
  simp [uintCleanup?,uintCast?,Value.forceAbiLazy,Value.asStorageWord?,norm,
    Nat.not_le_of_gt fit,Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]

def entryFrame (key cap number : Nat) : Source.Frame :=
  [("universeId_", .word key), ("totalTheoreticalSupplyAttoRep_", .word cap), ("repNumber_", .word number)]

def universeWord (before : State) (key : Nat) : Nat :=
  wordReplaceBitRange 0 248 (before.loadSlot 6) key

def markedEntry (c : Context) (before : State) (key cap number : Nat) : Runtime :=
  { ((CheckedWordCall.initial c before).withFrame
      (entryFrame key (Shared.norm cap) (Shared.norm number))).pushScope.pushScope.pushScope.pushScope with
    state := ((CheckedWordCall.initial c before).state.storeSlot 6 (universeWord before key)).storeSlot 7 (Shared.norm number) }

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

/-- Extract the certified metadata tail from the actual successful dispatch,
retaining the cleaned cap parameter and the exact two preceding stores. -/
theorem publicPrefix (before post : State) (sender self key cap number : Nat) (out : List Source.Value)
    (keyFit : key < 2^248)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
      (Child.callContext sender self) before [.word key,.word cap,.word number] = some (.returned post out)) :
    ∃ result, let c := Child.callContext sender self
      (Stmt.evalList 49995 model.core.table c (markedEntry c before key cap number)
        metadataTail).runWith [] = .ok result ∧
        post.storage = result.runtime.state.storage ∧ ∀ q err, result ≠ .reverted q err := by
  let c := Child.callContext sender self
  let raw := (CheckedWordCall.initial c before).withFrame (entryFrame key cap number) |>.pushScope
  let one := (CheckedWordCall.initial c before).withFrame (entryFrame key (Shared.norm cap) number) |>.pushScope
  let clean := (CheckedWordCall.initial c before).withFrame
    (entryFrame key (Shared.norm cap) (Shared.norm number)) |>.pushScope
  obtain ⟨f,res,bodyRun,abi⟩ := bodyEntry before post sender self key cap number out run
  obtain ⟨outer,inside,resEq⟩ := blockExecution 49999 _ _ _ _ _ bodyRun
  have storage := (abiStorage f before post res out abi).trans (resEq ▸ popStorage outer)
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
  have groupStore := storage.trans (outerEq ▸ popStorage group)
  have modifierRun := singletonExecution _ _ _ _ _ _ groupRun
  obtain ⟨modifier,modifierRun,groupEq⟩ := blockExecution 49997 _ _ _ _ _ modifierRun
  have modifierNR := popNotReverted modifier (groupEq ▸ groupNR)
  have modifierStore := groupStore.trans (groupEq ▸ popStorage modifier)
  have authRead : Frame.ReadOnly (.binary .eq .caller (.immutable "zoltar")) := reads _ (by decide)
  obtain ⟨_,captureRun⟩ := requireHead 49996 _ _ _ _ _ _ _ authRead modifierRun modifierNR
  have captureRun := singletonExecution _ _ _ _ _ _ captureRun
  obtain ⟨captured,capturedRun,captureEq⟩ := captureExecution 49996 _ _ _ _ _ captureRun
  have capturedStore : post.storage = captured.runtime.state.storage := by
    cases captured <;> simpa only [captureEq,Result.runtime] using modifierStore
  have capturedNR : ∀ q err, captured ≠ .reverted q err := by
    intro q err eq
    subst captured
    exact modifierNR q err captureEq
  obtain ⟨inner,innerRun,innerEq⟩ := blockExecution 49995 _ _ _ _ _ capturedRun
  have innerStore := capturedStore.trans (innerEq ▸ popStorage inner)
  have innerNR := popNotReverted inner (innerEq ▸ capturedNR)
  let start := clean.pushScope.pushScope.pushScope
  let keyed := { start with state := start.state.storeSlot 6 (universeWord before key) }
  have universeWrite : (ResolvedLValue.storageField "universeId").write c start (.word key) = .ok keyed := by
    have lookup : c.storageField? "universeId" = some (field .universe) := Init.layout .universe
    have norm : Shared.norm key = key := Nat.mod_eq_of_lt (lt_trans keyFit (by decide : 2^248 < R))
    simp [ResolvedLValue.write,Runtime.storeStorageFieldWithDeepClear,Runtime.storeStorageField,lookup,
      Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      coerceStorageWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,field,kind,scalar,slot,
      wordBytes,State.storeFieldWord,State.storeFieldSlot,StorageField.isPacked,Bind.bind,Except.bind,
      norm,keyed,start,clean,CheckedWordCall.initial,Runtime.withFrame,Runtime.pushScope,
      StorageField.packedBitOffset,StorageField.packedBitWidth,State.loadFieldSlot,universeWord,State.loadSlot]
  have universeStep : Stmt.eval 49995 model.core.table c start keyStore = pure (.normal keyed) := by
    unfold keyStore keyExpr
    exact scalarStoreRun _ _ _ _ _ _ _ _ (wordCast _ _ _ _ _ _ rfl (keyCleanup _ _ keyFit)) universeWrite
  have rest := ActualSuffix.advance _ _ _ _ _ _ _ universeStep innerRun
  have numberStep : Stmt.eval 49995 model.core.table c keyed repStore =
      pure (.normal (markedEntry c before key cap number)) := by
    rw [storeExec c keyed (Shared.norm number) 49994 rfl rfl, show Shared.norm (Shared.norm number) = Shared.norm number from Nat.mod_mod _ _]
    rfl
  have rest := ActualSuffix.advance _ _ _ _ _ _ _ numberStep rest
  exact ⟨inner,rest,innerStore,innerNR⟩

end Inv39.InitializerCap
