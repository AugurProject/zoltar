import Inv45PadCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Pad.Width
open Bytes

def paddedWidth (widthValue : Nat) (xs : List Nat) := List.replicate (widthValue-xs.length) 48++xs
private theorem literal48 (c : Context) (r : Runtime) :
    Expr.evalMemoryRefPreserving c r (.word 48)=pure (.word 48,r) := by rfl
def entry (r : Runtime) (widthValue : Nat) (v : Value) := r.withFrame [("value",v),("totalLength",.word widthValue),("_ret0",.bytes [])]
theorem zeroLoop (fuel : Nat) (widthValue : Nat) (capacity : widthValue≤18) (c : Context) (r : Runtime) (id len : Nat) (small : len≤widthValue)
    (ptr : r.lookupLocal? "padded"=some (.memoryRef id))
    (pad : r.lookupLocal? "paddingLength"=some (.word (widthValue-len)))
    (cell : r.loadMemory? id=some (.bytes (List.replicate widthValue 0))) :
    ∃m, SameElsewhere r m id ∧
      (Decimal.withMemory r m).loadMemory? id=some (.bytes (List.replicate (widthValue-len) 48++List.replicate len 0)) ∧
      Stmt.eval (fuel+(widthValue-len)+6) model.core.table c r zeros.value=pure (.normal (Decimal.withMemory r m)) := by
  have maximumWord : 18<Inv32Division.R := by decide
  have word : widthValue<R := lt_of_le_of_lt capacity (by decide)
  let data := List.replicate (widthValue-len) 48
  have size : data.length=widthValue-len := List.length_replicate
  have reads : CopyReads c r id "padded" 0 data (wvar "paddingLength") (varP "index") (num 48) := by
    constructor
    · intro m i _;rw [size];exact MulDiv.wordVar _ _ _ _ (by omega) ((lookup (by decide)).trans pad)
    · intro m i;exact (scopedLookup (by decide)).trans ptr
    · intro m i lt _;simp only [Nat.zero_add];exact Inv08.localReads _ _ _ _ rfl
    · intro m i lt _;simp only [data,List.getElem_replicate];exact literal48 _ _
  have initial : r.loadMemory? id=some (.bytes (copyBuffer [] data (List.replicate len 0) 0)) := by
    simpa [copyBuffer,size,←List.replicate_add,show widthValue-len+len=widthValue by omega] using cell
  obtain ⟨m,same,stored,run⟩ := copyLoop fuel _ _ _ id "padded" [] data (List.replicate len 0) _ _ _ reads
    (by simp [size];omega) (by simp) (by intro x h;have := List.eq_of_mem_replicate h;omega)
    (by intro x h;have := List.eq_of_mem_replicate h;omega) initial
  exact ⟨m,same,by simpa [data] using stored,by simpa only [size] using! run⟩
theorem appendLoop (fuel : Nat) (widthValue : Nat) (capacity : widthValue≤18) (c : Context) (r : Runtime) (id src : Nat) (xs : List Nat)
    (small : xs.length≤widthValue) (sane : ∀v∈xs,v<256) (distinct : src≠id)
    (ptr : r.lookupLocal? "padded"=some (.memoryRef id))
    (input : Ref r "valueBytes" src xs) (pad : r.lookupLocal? "paddingLength"=some (.word (widthValue-xs.length)))
    (cell : r.loadMemory? id=some (.bytes (List.replicate (widthValue-xs.length) 48++List.replicate xs.length 0))) :
    ∃m, SameElsewhere r m id ∧ (Decimal.withMemory r m).loadMemory? id=some (.bytes (paddedWidth widthValue xs)) ∧
      Stmt.eval (fuel+xs.length+6) model.core.table c r copy.value=pure (.normal (Decimal.withMemory r m)) := by
  have maximumWord : 18<Inv32Division.R := by decide
  have word : widthValue<R := lt_of_le_of_lt capacity (by decide)
  let before := List.replicate (widthValue-xs.length) 48
  let idx := Expr_binary BinaryOp_add (varP "paddingLength") (varP "index")
  let rhs := index (varP "valueBytes") (varP "index")
  have source (m i) (same : SameElsewhere r m id) : Ref (active r m i) "valueBytes" src xs :=
    ⟨(lookup (by decide)).trans input.pointer,(same src distinct).trans input.cell⟩
  have reads : CopyReads c r id "padded" before.length xs (size "valueBytes") idx rhs := by
    constructor
    · intro m i same
      exact Inv08.ReleaseQuote.readClean (Bytes.length c _ _ _ _ (source m i same)) (by omega)
    · intro m i;exact (scopedLookup (by decide)).trans ptr
    · intro m i lt _
      apply Inv08.ReleaseQuote.binary (Inv08.localReads _ _ _ _ ((scopedLookup (by decide)).trans pad))
        (Inv08.localReads _ _ "index" i rfl) .add (by intro h;cases h) (by intro h;cases h)
      simp only [before,List.length_replicate]
      exact Inv40.addWords _ _ _ (by omega)
    · intro m i lt same
      have ref : Ref (active r m i).pushScope "valueBytes" src xs :=
        ⟨(scopedLookup (by decide)).trans input.pointer,(same src distinct).trans input.cell⟩
      exact indexPreserved ref (by omega) (Inv08.localReads _ _ "index" i rfl) sane (List.getElem?_eq_getElem lt)
  obtain ⟨m,same,stored,run⟩ := copyLoop fuel _ _ _ id "padded" before xs [] _ _ _ reads
    (by simp [before];omega) (by intro x h;have := List.eq_of_mem_replicate h;omega) sane (by simp)
    (by simpa [before,copyBuffer] using cell)
  exact ⟨m,same,by simpa [paddedWidth,before] using stored,run⟩
theorem enoughRead (c : Context) (widthValue : Nat) (capacity : widthValue≤18) (r : Runtime) (src : Nat) (xs : List Nat) (small : xs.length≤widthValue)
    (ref : Ref r "valueBytes" src xs) (len : r.lookupLocal? "totalLength"=some (.word widthValue)) :
    Inv40.Reads c r (Shapes.ge (size "valueBytes") (wvar "totalLength")).value (if widthValue≤xs.length then 1 else 0) := by
  have maximumWord : 18<Inv32Division.R := by decide
  have bound : widthValue<R := lt_of_le_of_lt capacity (by decide)
  exact Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean (Bytes.length c r _ _ _ ref) (by omega))
    (MulDiv.wordVar c r _ _ bound len) .ge (by intro h;cases h) (by intro h;cases h)
    (Add.geWord _ _ _ (by omega) bound)
def frame (r : Runtime) (widthValue : Nat) (src retId : Nat) := r.withFrame [("value",.memoryRef src),("totalLength",.word widthValue),("_ret0",.memoryRef retId)]
theorem runData (fuel : Nat) (widthValue : Nat) (capacity : widthValue≤18) (c : Context) (r : Runtime) (src retId : Nat) (xs : List Nat)
    (small : xs.length≤widthValue) (sane : ∀v∈xs,v<256) (bound : src<r.nextMemory)
    (cell : r.loadMemory? src=some (.bytes xs)) (cap : c.memoryAllocationLimit?=none) :
    ∃s id, Retains r s ∧ id<s.nextMemory ∧ s.loadMemory? id=some (.bytes (paddedWidth widthValue xs)) ∧
      Stmt.evalList (fuel+25) model.core.table c (frame r widthValue src retId).pushScope.pushScope (actions.map Pattern.value)=
        pure (.returned s [.memoryRef id]) := by
  have maximumWord : 18<Inv32Division.R := by decide
  let t := model.core.table
  let a := (frame r widthValue src retId).pushScope.pushScope
  let b := a.declareLocal "valueBytes" (.memoryRef src)
  let p := r.nextMemory
  let buf := allocate b (List.replicate widthValue 0)
  let d := buf.declareLocal "padded" (.memoryRef p)
  let n := widthValue-xs.length
  let e := d.declareLocal "paddingLength" (.word n)
  have aliasExec := Bytes.aliasExec (fuel+24) t c a "valueBytes" "value" src rfl
  have ref : Ref b "valueBytes" src xs := ⟨rfl,cell⟩
  have cond := enoughRead c widthValue capacity b src xs small ref rfl
  by_cases full : widthValue≤xs.length
  · rw [ite_eq_left full] at cond
    have h := Inv32Blocks.branch (fuel+24) t c b _ (ret (varP "value")).value .skip true (cond _ (by decide))
    have stop := h.trans (Bytes.retRef (fuel+23) t c b "value" src rfl)
    refine ⟨b,src,⟨rfl,le_rfl,fun _ _=>rfl⟩,bound,by simpa [paddedWidth,Nat.sub_eq_zero_of_le full] using! cell,?_⟩
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ aliasExec).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ ((actions.map Pattern.value).drop 2) _ stop
  · rw [ite_eq_right full] at cond
    have word : widthValue<R := lt_of_le_of_lt capacity (by decide)
    have sk : Stmt.eval (fuel+25) t c b enough.value=pure (.normal b) :=
      (MulDiv.branchFalse (fuel+24) t c b _ _ _ cond).trans (by rw [show Stmt_skip.value=Stmt.skip from rfl,Stmt.eval])
    have al := Bytes.allocateBytes (fuel+24) t c b "padded" "totalLength" widthValue rfl (by omega) cap
    have bufRet := allocated b (List.replicate widthValue 0)
    have refD : Ref d "valueBytes" src xs := ⟨rfl,(bufRet.memory src bound).trans cell⟩
    have del := Add.declareWord (fuel+24) t "paddingLength" (Add.subRead (l:=wvar "totalLength") (m:=size "valueBytes") (MulDiv.wordVar c d "totalLength" widthValue word rfl)
      (Inv08.ReleaseQuote.readClean (Bytes.length c d _ _ _ refD) (by omega)) word (by omega) small)
    have fresh : e.loadMemory? p=some (.bytes (List.replicate widthValue 0)) := load b p _
    obtain ⟨m,first,filled,zs⟩ := zeroLoop (fuel+19-n) widthValue capacity c e p xs.length small rfl rfl fresh
    let f := Decimal.withMemory e m
    have refF : Ref f "valueBytes" src xs := ⟨rfl,(first src (Nat.ne_of_lt bound)).trans refD.cell⟩
    obtain ⟨m',second,final,cp⟩ := appendLoop (fuel+19-xs.length) widthValue capacity c f p src xs small sane (Nat.ne_of_lt bound) rfl refF rfl filled
    let g := Decimal.withMemory f m'
    have Z : fuel+19-n+(widthValue-xs.length)+6=fuel+25 := by dsimp [n];omega
    have C : fuel+19-xs.length+xs.length+6=fuel+25 := by omega
    rw [Z] at zs;rw [C] at cp
    refine ⟨g,p,⟨rfl,Nat.le_succ _,?_⟩,Nat.lt_succ_self _,final,?_⟩
    · intro j lt
      exact (second j (Nat.ne_of_lt lt)).trans ((first j (Nat.ne_of_lt lt)).trans (bufRet.memory j lt))
    · apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ aliasExec).trans
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ sk).trans
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ al).trans
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ del).trans
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ zs).trans
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ cp).trans
      exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ (Bytes.retRef (fuel+24) t c g "padded" p rfl)
theorem execution (fuel : Nat) (widthValue : Nat) (capacity : widthValue≤18) (c : Context) (r : Runtime) (xs : List Nat) (v : Value)
    (small : xs.length≤widthValue) (sane : ∀v∈xs,v<256) (input : Decimal.Holds r xs v) (cap : c.memoryAllocationLimit?=none) :
    ∃after id, Retains r after ∧ id<after.nextMemory ∧ after.loadMemory? id=some (.bytes (paddedWidth widthValue xs)) ∧
      Stmt.eval (fuel+27) model.core.table c (entry r widthValue v) fn.body=pure (.returned after [.memoryRef id]) := by
  have maximumWord : 18<Inv32Division.R := by decide
  let t := model.core.table
  have beginValue : ∃s src, Retains r s ∧ src<s.nextMemory ∧ s.loadMemory? src=some (.bytes xs) ∧
      Stmt.eval (fuel+26) t c (entry r widthValue v).pushScope (localize "value").value=
        pure (.normal (entry s widthValue (.memoryRef src)).pushScope) := by
    cases input with
    | direct =>
      refine ⟨allocate r xs,r.nextMemory,allocated r xs,Nat.lt_succ_self _,load r _ _,?_⟩
      change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "value")=_
      rw [Stmt.eval];rfl
    | @ref id bound cell =>
      refine ⟨r,id,unchanged r,bound,cell,?_⟩
      change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "value")=_
      rw [Stmt.eval];rfl
  obtain ⟨s,src,keep,bound,cell,loc⟩ := beginValue
  let e := entry s widthValue (.memoryRef src)
  let a := allocate s []
  have set := Inv32FloorFastPath.cleanParamExec (fuel+25) t c e.pushScope "totalLength" widthValue (lt_of_le_of_lt capacity (by decide)) rfl
    (by simp [e,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,LocalEnv.assign?,
      LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have retLocal : Stmt.eval (fuel+26) t c e.pushScope Decimal.initRet.value=pure (.normal (frame a widthValue src s.nextMemory).pushScope) := by
    change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "_ret0")=_
    rw [Stmt.eval];rfl
  have alloc := allocated s []
  obtain ⟨after,id,preserve,idBound,bytes,run⟩ := runData fuel widthValue capacity c a src s.nextMemory xs small sane
    (lt_of_lt_of_le bound alloc.next) ((alloc.memory _ bound).trans cell) cap
  have bodyExec := Inv32FloorFastPath.blockReturned (fuel+25) t c (frame a widthValue src s.nextMemory).pushScope after _ [.memoryRef id] run
  have allKeep := trans keep (trans alloc preserve)
  refine ⟨after.popScope.popScope,id,⟨allKeep.state,allKeep.next,allKeep.memory⟩,idBound,bytes,?_⟩
  rw [source];apply Inv32FloorFastPath.blockReturned (fuel+26) t c (entry r widthValue v) after.popScope _
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ loc).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ set).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ retLocal).trans
  exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ bodyExec
theorem call (fuel : Nat) (widthValue : Nat) (capacity : widthValue≤18) (c : Context) (r : Runtime) (src count : String) (xs : List Nat) (id : Nat) (targets : List String)
    (small : xs.length≤widthValue) (sane : ∀v∈xs,v<256) (bound : id<r.nextMemory) (input : Ref r src id xs)
    (width : r.lookupLocal? count=some (.word widthValue)) (cap : c.memoryAllocationLimit?=none) :
    ∃after out, Retains r after ∧ out<after.nextMemory ∧ after.loadMemory? out=some (.bytes (paddedWidth widthValue xs)) ∧ after.locals=r.locals ∧
      Stmt.eval (fuel+28) model.core.table c r (.internalCall targets key [.var src,.var count])=internalCallAssign after targets [.memoryRef out] := by
  have maximumWord : 18<Inv32Division.R := by decide
  let empty := {r with locals:=[]}
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have arg : Expr.evalRefArg c r (.var src)=pure (.memoryRef id,r) := by
    simp [Expr.evalRefArg,Runtime.lookupStorageBase?,Runtime.lookupMemoryRef?,input.pointer]
  have args : Expr.evalRefArgList c r [.var src,.var count]=pure ([.memoryRef id,.word widthValue],r) := by
    change Expr.evalRefArgListFuel (_+1+1+1) c r [.var src,.var count]=_
    simp only [Expr.evalRefArgListFuel,arg,Inv32ProductCall.wordArg _ _ _ _ width,Inv08.Authority.bindPure]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.memoryRef id,.word widthValue] r=some (entry empty widthValue (.memoryRef id),r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs];simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,Ty.coerceValue?,Ty.defaultValue,entry,empty,Runtime.withFrame]
  obtain ⟨done,out,keep,ok,mem,ev⟩ := execution fuel widthValue capacity {c with checked:=true} empty xs (.memoryRef id) small sane (.ref bound input.cell) cap
  let after := {done with locals:=r.locals}
  refine ⟨after,out,⟨keep.state,keep.next,keep.memory⟩,ok,mem,rfl,?_⟩
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Bind.bind,Except.bind,after]
end Inv45.Pad.Width
