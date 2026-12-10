import Inv45MainQuestionAlias
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainPublic
open Public

theorem aliasUintEval (c : Context) (r : Runtime) (q i : Nat) (v out : Value) (bits : Nat) (I : i<R)
    (look : r.lookupLocal? "question"=some (questionRef q))
    (load : r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word i]=.ok v)
    (plain : r.derefMemoryValue v=.ok v) (clean : uintCleanup? c.checked bits v=.ok out) :
    Expr.eval c r (.castOp .uintCleanup bits (questionMemberP i).value)=pure (out,r) := by
  have ev := aliasMemberEval c r q i v I look load plain
  change Expr.evalFuel 5 c r (.castOp .uintCleanup bits (questionMemberP i).value)=_
  rw [Expr.evalFuel]
  change (do let (value,next) ← Expr.eval c r (questionMemberP i).value
             let value ← liftM (uintCleanup? c.checked bits value)
             pure (value,next))=_
  rw [ev];simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,clean]

theorem aliasIntEval (c : Context) (r : Runtime) (q i : Nat) (v out : Value) (bits : Nat) (I : i<R)
    (look : r.lookupLocal? "question"=some (questionRef q))
    (load : r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word i]=.ok v)
    (plain : r.derefMemoryValue v=.ok v) (clean : intCleanup? c.checked bits v=.ok out) :
    Expr.eval c r (.castOp .intCleanup bits (questionMemberP i).value)=pure (out,r) := by
  have ev := aliasMemberEval c r q i v I look load plain
  change Expr.evalFuel 5 c r (.castOp .intCleanup bits (questionMemberP i).value)=_
  rw [Expr.evalFuel]
  change (do let (value,next) ← Expr.eval c r (questionMemberP i).value
             let value ← liftM (intCleanup? c.checked bits value)
             pure (value,next))=_
  rw [ev];simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,clean]

theorem aliasChecked (c : Context) (r : Runtime) (q n : Nat) (lo hi : Int) (unit : List Nat)
    (look : r.lookupLocal? "question"=some (questionRef q))
    (N : n<R) (L : Signed.inRange lo) (H : Signed.inRange hi)
    (ticks : wordBitRange 96 120 (r.state.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : r.state.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit) :
    Expr.eval c r (.castOp .uintCleanup 256 (questionMemberP 4).value)=pure (.word n,r) ∧
    Expr.eval c r (.castOp .intCleanup 256 (questionMemberP 5).value)=pure (.int (Signed.word lo),r) ∧
    Expr.eval c r (.castOp .intCleanup 256 (questionMemberP 6).value)=pure (.int (Signed.word hi),r) ∧
    Expr.eval c r (questionMemberP 7).value=pure (.bytes unit,r) := by
  obtain ⟨a,b,d,e⟩ := aliasReadback c r q n lo hi unit ticks low high bytes
  exact ⟨aliasUintEval c r q 4 _ _ 256 (by decide) look a rfl (Inv32Guards.cleanupWord c.checked n N),
    aliasIntEval c r q 5 _ _ 256 (by decide) look b rfl (Signed.clean c.checked lo L),
    aliasIntEval c r q 6 _ _ 256 (by decide) look d rfl (Signed.clean c.checked hi H),
    aliasMemberEval c r q 7 _ (by decide) look e rfl⟩

theorem aliasUnitHoist (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (q : Nat) (unit : List Nat)
    (look : r.lookupLocal? "question"=some (questionRef q))
    (load : r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 7]=.ok (.bytes unit)) :
    Stmt.eval (fuel+1) t c r (.memoryVarDecl .bytesCalldata "_ic_arg_1" (some (questionMemberP 7).value))=
      pure (.normal ((Bytes.allocate r unit).declareLocal "_ic_arg_1" (.memoryRef r.nextMemory))) := by
  have ev := aliasMemberEval c r q 7 _ (by decide) look load rfl
  have base : r.lookupStorageBase? "question"=some (.slot (questionSlot q) questionLayout) := by
    simp [Runtime.lookupStorageBase?,look,questionRef]
  have ref : Expr.memoryRefOrValue c r (questionMemberP 7).value=pure (none,some (.bytes unit),r) := by
    change Expr.memoryRefOrValueFuel 5 c r (.index (.var "question") (.word 7))=_
    rw [Expr.memoryRefOrValueFuel.eq_def]
    simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,base,Option.isSome_some,Bool.false_or,ite_true]
    change (do let (value,next) ← Expr.eval c r (questionMemberP 7).value;pure (none,some value,next))=_
    rw [ev];rfl
  rw [Stmt.eval];dsimp only;rw [ref]
  rfl

#print axioms aliasChecked
end Inv45.MainPublic
