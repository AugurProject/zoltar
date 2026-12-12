import Trading38PermitBody
import Trading38PermitGrantWf
import Trading38WorldWf
import Trading38AuthWorld
import Trading38DeclaredLocals
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Auth
open Inv39
def TwinWf (s : State) := StorageMap.WF s.storage ∧ StorageMap.WF s.transient
def permittedWf (base : State) (owner spender value : Nat) (post : State) :=
  permittedSlots base owner spender value post ∧ TwinWf post
theorem permitExecutionWf (n o sp v deadline vv : Nat) (c : Context) (r : Runtime) (cond : Source.Expr) (hash sig : Source.Stmt)
    (ow : o<2^160) (sw : sp<2^160) (vf : v<R) (df : deadline<R) (byte : vv<256) (wf : StorageMap.WF r.state.storage) (tf : StorageMap.WF r.state.transient)
    (safe : safeEnv r.locals) (O : r.lookupLocal? "owner"=some (.word o)) (S : r.lookupLocal? "spender"=some (.word sp))
    (V : r.lookupLocal? "value"=some (.word v)) (D : r.lookupLocal? "deadline"=some (.word deadline)) (B : r.lookupLocal? "v"=some (.word vv))
    (condOK : pureExpr cond) (hashOK : sigTerms permitWatch hash) (sigOK : sigTerms permitWatch sig)
    (layout : NonceLayout c) (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls) :
    Fold.Ensures (Stmt.eval (n+15) pairModel.core.table c r (permitBody cond hash sig)) (normal (fun q=>permittedWf r.state o sp v q.state)) := by
  let t := pairModel.core.table
  let out := r.pushScope
  let inner := out.pushScope
  let P := fun q : Runtime=>permittedWf r.state o sp v q.state
  have sk : Stmt.eval (n+14) t c out .skip=pure (.normal out) := by rw [Stmt.eval]
  have val := cleanAt (n+13) 256 v c out t "value" (.inr rfl) vf V
  have dl := cleanAt (n+13) 256 deadline c out t "deadline" (.inr rfl) df D
  have bv := cleanAt (n+13) 8 vv c out t "v" (.inl rfl) byte B
  unfold permitBody; apply inBlock (P:=P)
  · change Fold.Ensures (Stmt.evalList (n+14) t c out (.skip::.skip::clean 256 "value"::clean 256 "deadline"::clean 8 "v"::.skip::.skip::_)) (normal P)
    rw [seqStep _ _ _ _ _ _ _ sk,seqStep _ _ _ _ _ _ _ sk,seqStep _ _ _ _ _ _ _ val,seqStep _ _ _ _ _ _ _ dl,
      seqStep _ _ _ _ _ _ _ bv,seqStep _ _ _ _ _ _ _ sk,seqStep _ _ _ _ _ _ _ sk]
    apply endWith; apply inBlock (P:=P)
    · apply pass (requireOnly (n+12) c t inner cond _ (readSound _ condOK))
      intro first eq; subst first
      have owner : inner.lookupLocal? "owner"=some (.word o) := O
      have startSafe : safeEnv inner.locals := safeCons _ _ (safeCons _ _ safe (by simp)) (by simp)
      apply pass (bumpDecl (n+12) o c inner t owner layout)
      intro mid bumpOK; obtain ⟨nv,rfl⟩ := bumpOK
      let base := inner.state.storeSlot (nonceSlot o) nv
      let afterInc := ({inner with state:=base} : Runtime).declareLocal "nonce" (.word (inner.state.loadSlot (nonceSlot o)))
      have sv : safeEnv afterInc.locals := (declare (fun _=>false) ({inner with state:=base} : Runtime) "nonce" (.word (inner.state.loadSlot (nonceSlot o))) rfl (.inr trivial) startSafe (by simp [inner,out,Runtime.pushScope])).1
      have live : afterInc.locals≠[] := by
        unfold afterInc Runtime.declareLocal; dsimp only; cases inner.locals <;> simp [LocalEnv.declare]
      have gs : ∀ x∈[hash,sig],guards false permitWatch t c x := by
        intro x xm; rcases List.mem_cons.mp xm with rfl|h
        · exact sigGuard _ _ _ _ hashOK
        · obtain rfl := List.mem_singleton.mp h; exact sigGuard _ _ _ _ sigOK
      apply prefixSeq (w:=permitWatch) (ss:=[hash,sig]) (n+13) afterInc sv live gs [grant.value]
      intro q rel
      have sameLocal (k : String) (wk : permitWatch k=true) (kn : "nonce"≠k) : q.lookupLocal? k=r.lookupLocal? k := by
        rw [keepLocal rel k wk]
        unfold afterInc
        rw [otherDeclared _ _ _ _ kn]
        rfl
      obtain ⟨own,spnd,value⟩ : q.lookupLocal? "owner"=some (.word o) ∧ q.lookupLocal? "spender"=some (.word sp) ∧
          q.lookupLocal? "value"=some (.word v) := ⟨(sameLocal _ (by decide) (by decide)).trans O,
          (sameLocal _ (by decide) (by decide)).trans S,(sameLocal _ (by decide) (by decide)).trans V⟩
      apply endWith; apply Fold.weaken (grantsFramed n c q o sp v ow sw vf own spnd value fields events)
      have beforeGrant := echoWf rel.world (wfStore r.state _ _ wf) tf
      intro res done; cases res with
      | normal fin=>
        refine ⟨⟨nv,?_⟩,?_,?_⟩
        · intro k
          have a : fin.state.loadSlot k=(q.state.storeSlot (Trading38.Allowance.slot o sp) v).loadSlot k := by
            simp only [State.loadSlot,show fin.state.storage=_ from done.1]
          rw [a,loadAfterWrite,loadAfterWrite]
          split
          · rfl
          · exact echoSlots rel.world (.inr rfl) (wfStore r.state _ _ wf) tf k
        · rw [done.1]
          exact wfStore _ _ _ beforeGrant.1
        · rw [done.2]
          exact beforeGrant.2
      | _=>exact done
    · exact fun _ h=>h
  · exact fun _ h=>h
end Trading38.Auth
