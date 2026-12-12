import Inv45MainQuestionReads
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainPublic
open Public
open Bytes
set_option maxHeartbeats 8000000
set_option maxRecDepth 4096

private theorem decl (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (ty : Source.Ty) (name : String) (e : Source.Expr) (v : Value)
    (ev : Expr.eval c r e=pure (v,r)) (co : ty.coerceValue? v=some v) :
    Stmt.eval (fuel+1) t c r (.varDecl ty name (some e))=pure (.normal (r.declareLocal name v)) := by
  rw [Stmt.eval];dsimp only;rw [ev];change (match ty.coerceValue? v with
    | some w => (pure (.normal (r.declareLocal name w)) : SolI Result)
    | none => pure (.reverted r RevertData.typeMismatch))=_
  rw [co]

-- This is the actual generated frame, including the return-buffer binding.
def joinPayout (r : Runtime) (_n k : Nat) :=
  r.declareLocal "_ic_arg_0" (.word k)
def joinUnit (r : Runtime) (n k : Nat) (unit : List Nat) :=
  ((joinPayout r n k).allocMemory (.bytes unit)).1.declareLocal "_ic_arg_1" (.memoryRef r.nextMemory)
def joinTicks (r : Runtime) (n k : Nat) (unit : List Nat) :=
  (joinUnit r n k unit).declareLocal "_ic_arg_2" (.word n)
def joinLow (r : Runtime) (n k : Nat) (lo : Int) (unit : List Nat) :=
  (joinTicks r n k unit).declareLocal "_ic_arg_3" (.int (Signed.word lo))
def joinArgs (r : Runtime) (n k : Nat) (lo hi : Int) (unit : List Nat) :=
  (joinLow r n k lo unit).declareLocal "_ic_arg_4" (.int (Signed.word hi))

 theorem innerJoin (fuel : Nat) (c : Context) (r base : Runtime) (q n k : Nat) (lo hi : Int) (unit : List Nat)
    (shape : r=base.declareLocal "_sol_hoist_0" (.memoryRef (r.nextMemory-1)))
    (look : r.lookupLocal? "question"=some (questionRef q))
    (second : r.lookupLocal? "secondPart"=some (.word k))
    (outer : r.lookupLocal? "_sol_hoist_0"=some (.memoryRef (r.nextMemory-1)))
    (ticks : wordBitRange 96 120 (r.state.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : r.state.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (pos : 0<n) (valid : k≤n) (len : unit.length<R) (sane : ∀ch∈unit,ch<256)
    (cap : c.memoryAllocationLimit?=none) :
    ∃a id, id<a.nextMemory ∧ a.loadMemory? id=some (.bytes (Text.label
      (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k))) ∧
      Stmt.eval (fuel+108) model.core.table c r scalarJoin.value=
        pure (.normal ((localsOf a base).declareLocal "_sol_hoist_0" (.memoryRef id))) := by
  let t := model.core.table
  let s := r.pushScope
  let p := joinPayout s n k
  let u := joinUnit s n k unit
  let ts := joinTicks s n k unit
  let ls := joinLow s n k lo unit
  let args := joinArgs s n k lo hi unit
  let init := (allocate args []).declareLocal scalarSlot (.memoryRef args.nextMemory)
  have NR : n<R := lt_trans N (by decide)
  have Q (x : Runtime) (state : x.state=r.state) (loc : x.lookupLocal? "question"=some (questionRef q)) :=
    aliasChecked c x q n lo hi unit loc NR L H
      (by rw [state];exact ticks) (by rw [state];exact low) (by rw [state];exact high) (by rw [state];exact bytes)
  have qU : u.lookupLocal? "question"=some (questionRef q) := by
    simpa [u,p,s,joinUnit,joinPayout,Runtime.allocMemory,Runtime.declareLocal,Runtime.pushScope,
      Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using look
  have qT : ts.lookupLocal? "question"=some (questionRef q) := by
    simpa [ts,joinTicks,Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using! qU
  have qL : ls.lookupLocal? "question"=some (questionRef q) := by
    simpa [ls,joinLow,Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using! qT
  have K : k<R := lt_of_le_of_lt valid NR
  have pay := Add.declareWord (fuel+106) t "_ic_arg_0" (MulDiv.wordVar c s "secondPart" k K second)
  have qP : p.lookupLocal? "question"=some (questionRef q) := by
    simpa [p,s,joinPayout,Runtime.allocMemory,Runtime.declareLocal,Runtime.pushScope,
      Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using look
  have load := (aliasReadback c p q n lo hi unit ticks low high bytes).2.2.2
  have un := aliasUnitHoist (fuel+106) t c p q unit qP load
  have dT := decl (fuel+106) t c u .uint256 "_ic_arg_2" _ (.word n) (Q u rfl qU).1 rfl
  have dL := decl (fuel+106) t c ts .int256 "_ic_arg_3" _ (.int (Signed.word lo)) (Q ts rfl qT).2.1 rfl
  have dH := decl (fuel+106) t c ls .int256 "_ic_arg_4" _ (.int (Signed.word hi)) (Q ls rfl qL).2.2.1 rfl
  have blank := Bytes.blank (fuel+106) t c args scalarSlot
  have ub : s.nextMemory<args.nextMemory := Nat.lt_succ_self _
  have str : args.loadMemory? s.nextMemory=some (.bytes unit) := Bytes.load p s.nextMemory unit
  have strI : init.loadMemory? s.nextMemory=some (.bytes unit) :=
    ((allocated args []).memory s.nextMemory ub).trans str
  obtain ⟨returned,out,kept,holds,localEq,call⟩ := MainScalar.call (fuel+2) c init s.nextMemory n k lo hi unit
    "_ic_arg_0" "_ic_arg_1" "_ic_arg_2" "_ic_arg_3" "_ic_arg_4" [scalarSlot]
    L H rise N pos valid strI (lt_of_lt_of_le ub (allocated args []).next)
    len sane cap rfl rfl rfl rfl rfl
  obtain ⟨a,id,stay,bound,cell,assignRes⟩ := captureTop returned args scalarSlot args.nextMemory _ out localEq holds
  let mid := (localsOf a args).declareLocal scalarSlot (.memoryRef id)
  let dst := (localsOf a base).declareLocal "_sol_hoist_0" (.memoryRef id)
  let done := dst.withFrame [(scalarSlot,.memoryRef id),("_ic_arg_4",.int (Signed.word hi)),
    ("_ic_arg_3",.int (Signed.word lo)),("_ic_arg_2",.word n),("_ic_arg_1",.memoryRef s.nextMemory),("_ic_arg_0",.word k)]
  have captured := Inv32Internal.capture (fuel+106) t c init mid [scalarSlot] _ (call.trans assignRes)
  have raw : mid.assignLocalRaw? "_sol_hoist_0" (.memoryRef id)=some done := by
    have localShape : r.locals=(base.declareLocal "_sol_hoist_0" (.memoryRef (r.nextMemory-1))).locals := congrArg Runtime.locals shape
    cases h : base.locals <;> simp [mid,done,dst,args,s,joinArgs,joinLow,joinTicks,joinUnit,joinPayout,
      localsOf,Runtime.allocMemory,Runtime.assignLocalRaw?,Runtime.withFrame,Runtime.pushScope,
      Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,Frame.assign?,localShape,h,scalarSlot]
  have target : mid.lookupLocal? "_sol_hoist_0"=some (.memoryRef (r.nextMemory-1)) := by
    simpa [mid,args,ls,ts,u,p,s,joinArgs,joinLow,joinTicks,joinUnit,joinPayout,localsOf,
      Runtime.allocMemory,Runtime.pushScope,Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,scalarSlot] using outer
  have copy := copyRef (fuel+106) t c mid done "_sol_hoist_0" scalarSlot (r.nextMemory-1) id target (declarePtr _ _ _) raw
  have run : Stmt.evalList (fuel+107) t c s (scalarJoinSteps.map Inv32Shapes.Pattern.value)=pure (.normal done) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ pay).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ un).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dT).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dL).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dH).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ blank).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ captured).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copy).trans
    change Stmt.evalList (fuel+107) t c done []=_
    rw [Stmt.evalList.eq_def]
  refine ⟨a,id,bound,cell,?_⟩
  change Stmt.eval _ _ _ _ (.block _)=_
  rw [Stmt.eval];dsimp only
  change (do let result ← Stmt.evalList (fuel+107) t c s (scalarJoinSteps.map Inv32Shapes.Pattern.value)
             pure (Result.mapRuntime Runtime.popScope result))=_
  rw [run];rfl

#print axioms innerJoin
end Inv45.MainPublic
