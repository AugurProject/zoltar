import Trading38PublicPermit
import Trading38PermitExecutionWf
import Trading38PermitLink
import Trading38WfEntry
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
theorem actualPermitWf (c : Context) (s after : State) (o sp v deadline vv rr ss : Nat) (out : List Source.Value)
    (ow : o<2^160) (sw : sp<2^160) (vf : v<R) (df : deadline<R) (byte : vv<256)
    (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient) (noValue : c.value=0)
    (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "permit") c s
      (permitArgs o sp v deadline vv rr ss)=some (.returned after out)) :
    TwinWf after := by
  obtain ⟨f,found,ps,rs,cond,hash,sig,body,condOK,hashOK,sigOK⟩ := permitLinked
  have layout : NonceLayout c := by
    simpa only [NonceLayout,Context.storageField?,fields] using currentNonceLayout
  let fr := permitFrame o sp v deadline vv rr ss
  let first := (CheckedWordCall.initial c s).withFrame fr
  have frame : f.initialFrame? (permitArgs o sp v deadline vv rr ss)=some fr := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [fr,permitFrame,permitParams,permitArgs,BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?]
  have safe : safeEnv first.locals := by
    intro frame h; change frame∈[fr] at h; obtain rfl := List.mem_singleton.mp h
    intro p mem; rcases p with ⟨k,x⟩; apply Or.inr
    simp [fr,permitFrame] at mem; rcases mem with ⟨rfl,rfl⟩|⟨rfl,rfl⟩|⟨rfl,rfl⟩|⟨rfl,rfl⟩|⟨rfl,rfl⟩|⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;> trivial
  apply entryWf s after c f _ _ out fr 50000 found frame (by simp [FunctionDef.acceptsValue,noValue,wordEq]) _ run
  rw [body]
  apply Fold.weaken (permitExecutionWf 49985 o sp v deadline vv c first cond hash sig ow sw vf df byte wf tf safe rfl rfl rfl rfl rfl condOK hashOK sigOK layout fields events)
  intro result kept
  cases result <;> first | exact kept.2 | exact kept
end Trading38.Auth
