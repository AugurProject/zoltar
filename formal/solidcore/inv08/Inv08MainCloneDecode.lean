import Inv08MainCloneLoop
import Inv08MainCloneBindings
import Inv03Expressions
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies Inv32FloorStart
namespace Inv08.MainClone

theorem memorySetup (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) :
    let start := ((boundEntry r 0).pushScope.pushScope).pushScope
    Stmt.eval (n+1) t c start memoryDecl.value = pure (.normal (withCode c r 0)) := by
  let st := ((boundEntry r 0).pushScope.pushScope).pushScope
  have ref : Expr.memoryRefOrValue c st selfCode.value = pure (none,some (.bytes (bytes c r)),st) := by
    change Expr.memoryRefOrValueFuel 4 c st (.envBytesLookup .accountCode .self) = _
    rw [Expr.memoryRefOrValueFuel]
    change (do let (v,next) ← Expr.evalFuel 3 c st selfCode.value
               pure (none,some v,next)) = _
    rw [selfRead]; rfl
    all_goals simp
  change Stmt.eval _ t c st (.memoryVarDecl .bytesCalldata "#extcode" (some selfCode.value)) = _
  rw [Stmt.eval]
  dsimp only
  rw [ref]
  change (match st.declareMemoryLocal .bytesCalldata "#extcode" (.bytes (bytes c r)) with
          | some next => (pure (.normal next) : SolI Result)
          | none => pure (.reverted st RevertData.typeMismatch)) = _
  have allocated : st.declareMemoryLocal .bytesCalldata "#extcode" (.bytes (bytes c r)) = some (withCode c r 0) := by
    simp [Runtime.declareMemoryLocal,Ty.coerceValue?,Runtime.memoryStoredValue,Bind.bind,Option.bind]
    rfl
  rw [allocated]

theorem offsetRead (c : Context) (r : Runtime)
    (ix : r.lookupLocal? "index"=some (.word 0)) : Inv40.Reads c r offsetValue.value 45 := by
  have I := ReleaseQuote.readClean (localReads c r "index" 0 ix) (by decide : 0<R)
  have product := double (ReleaseQuote.binary I (literal c r 32 (by decide)) .mul
    (by intro h; cases h) (by intro h; cases h) (Inv03.Expressions.mulWord c.checked 0 32 (by decide) (by decide) (by decide))) (by decide)
  exact double (ReleaseQuote.binary (literal c r 45 (by decide)) product .add
    (by intro h; cases h) (by intro h; cases h) (Inv40.addWords c.checked 45 0 (by decide))) (by decide)

theorem sizeTest (c : Context) (r : Runtime) (size : (bytes c r).length=77)
    (ix : r.lookupLocal? "index"=some (.word 0))
    (count : r.lookupLocal? "count"=some (.word 1)) : valid.value.eval c r=pure (.word 1,r) := by
  have I := ReleaseQuote.readClean (localReads c r "index" 0 ix) (by decide : 0<R)
  have C := ReleaseQuote.readClean (localReads c r "count" 1 count) (by decide : 1<R)
  have inside := ReleaseQuote.binary I C .lt (by intro h; cases h) (by intro h; cases h)
    (Inv32QuoteExpr.lt c.checked 0 1 (by decide) (by decide))
  have read := sizeRead c r
  rw [size] at read
  have L := ReleaseQuote.readClean read (by decide : 77<R)
  have product := double (ReleaseQuote.binary C (literal c r 32 (by decide)) .mul
    (by intro h; cases h) (by intro h; cases h)
    (Inv03.Expressions.mulWord c.checked 1 32 (by decide) (by decide) (by decide))) (by decide)
  have start := yes (other:=Source.Expr.word 45) (literal c r 1 (by decide)) (literal c r 45 (by decide))
  have sum := double (ReleaseQuote.binary start product .add (by intro h; cases h) (by intro h; cases h)
    (Inv40.addWords c.checked 45 32 (by decide))) (by decide)
  have equal := ReleaseQuote.binary L sum .eq (by intro h; cases h) (by intro h; cases h)
    (Inv32WideGuards.eqWord c.checked 77 77 (by decide) (by decide))
  exact andTrue inside equal _ (Nat.le_succ _)

set_option maxHeartbeats 1200000 in
theorem decodeBlock (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (size : (bytes c r).length=77) :
    let val := prefixWord (bytes c r) 32
    Stmt.eval (n+40) t c ((boundEntry r 0).pushScope.pushScope) codeBlock.value =
      pure (.normal ((boundEntry (post c r) val).pushScope.pushScope)) := by
  let val := prefixWord (bytes c r) 32
  let doneR := working c r 0 32 val
  let finish := working c r val 32 val
  have mem := memorySetup (n+38) t c r
  have zeroOffset := Inv32Hoist.declEval (n+38) t c (withCode c r 0) "#extoffset" .uint256 (.word 0) 0
    (literal _ _ _ (by decide) _ (Nat.le_succ _)) (by rfl)
  let off0 := withOffset c r 0 0
  let off45 := withOffset c r 0 45
  have set := Inv32Assign.scalarCast (n+36) t {c with checked:=false} off0.pushScope off45.pushScope
    "#extoffset" 0 45 .uintCleanup 256 _ rfl
    (offsetRead _ _ rfl _ (Nat.le_succ _)) (by dsimp [off0,off45];write_current_clone)
  have uncheck : Stmt.eval (n+39) t c off0 (unchecked (block [assign "#extoffset" offsetValue])).value=
      pure (.normal off45) := by
    change Stmt.eval _ _ _ _ (.unchecked (block [assign "#extoffset" offsetValue]).value)=_
    rw [Stmt.eval]
    exact Inv32Hoist.block _ _ _ _ off45.pushScope _
      ((seqStep _ _ _ _ _ _ [] set).trans (by rw [Stmt.evalList]))
  have zeroIndex := Inv32Hoist.declEval (n+38) t c off45 "#extindex" .uint256 (.word 0) 0
    (literal _ _ _ (by decide) _ (Nat.le_succ _)) (by rfl)
  have zeroWord := Inv32Hoist.declEval (n+38) t c (counted c r 0 0) "#extword" .uint256 (.word 0) 0
    (literal _ _ _ (by decide) _ (Nat.le_succ _)) (by rfl)
  have clear := Inv32Writes.constant (n+38) t c (working c r 0 0 0) (working c r 0 0 0) "#extword" 0 0 rfl
    (by write_current_clone; rfl)
  have run : Stmt.eval (n+39) t c (working c r 0 0 0) (.whileLoop more.value iteration.value)=
      pure (.normal doneR) := by
    rw [Stmt.eval];exact loop (n+3) 32 0 t c r rfl size
  have fit := prefixWordBound (bytes c r) 32 (by decide)
  have read := ReleaseQuote.readClean (castBits (localReads c doneR "#extword" val rfl) 256 (by decide) (by decide) fit) fit
  have store := Inv32Assign.scalarCast (n+38) t c doneR finish "value" 0 val .uintCleanup 256 _ rfl
    (read _ (Nat.le_succ _)) (by dsimp [doneR,finish];write_current_clone)
  have nilStep : Stmt.evalList (n+39) t c finish []=pure (.normal finish) := by rw [Stmt.evalList]
  exact Inv32Hoist.block _ _ _ _ finish _ ((seqStep _ _ _ _ _ _ _ mem).trans
    ((seqStep _ _ _ _ _ _ _ zeroOffset).trans ((seqStep _ _ _ _ _ _ _ uncheck).trans
    ((seqStep _ _ _ _ _ _ _ zeroIndex).trans ((seqStep _ _ _ _ _ _ _ zeroWord).trans
    ((seqStep _ _ _ _ _ _ _ clear).trans ((seqStep _ _ _ _ _ _ _ run).trans
    ((seqStep _ _ _ _ _ _ _ store).trans nilStep))))))))

set_option maxHeartbeats 1200000 in
theorem decode (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (size : (bytes c r).length=77) :
    Stmt.eval (n+42) t c (boundEntry r 0) body.value=
      pure (.normal (boundEntry (post c r) (prefixWord (bytes c r) 32))) := by
  let src := boundEntry r 0
  let inner := src.pushScope.pushScope
  let value := prefixWord (bytes c r) 32
  let finish := (boundEntry (post c r) value).pushScope.pushScope
  have check := Inv32QuoteGuard.requireEval (n+39) t c inner _ true "Module requires a clone"
    (sizeTest c inner size rfl rfl)
  have decoded := decodeBlock n t c r size
  have main := Inv32Hoist.block (n+40) t c src.pushScope finish _
    ((seqStep _ _ _ _ _ _ _ check).trans ((seqStep _ _ _ _ _ _ [] decoded).trans
    (by rw [Stmt.evalList])))
  have I := Inv32Assign.scalarCast (n+40) t c src.pushScope src.pushScope "index" 0 0 .uintCleanup 256 _ rfl
    (ReleaseQuote.readClean (localReads c _ "index" 0 rfl) (by decide) _ (Nat.le_succ _))
    (by dsimp [src];write_current_clone)
  have C := Inv32Assign.scalarCast (n+40) t c src.pushScope src.pushScope "count" 1 1 .uintCleanup 256 _ rfl
    (ReleaseQuote.readClean (localReads c _ "count" 1 rfl) (by decide) _ (Nat.le_succ _))
    (by dsimp [src];write_current_clone)
  have S : Stmt.eval (n+41) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32Hoist.block _ _ _ _ finish.popScope _
    ((seqStep _ _ _ _ _ _ _ I).trans ((seqStep _ _ _ _ _ _ _ C).trans
    ((seqStep _ _ _ _ _ _ _ S).trans ((seqStep _ _ _ _ _ _ [] main).trans
    (by rw [Stmt.evalList])))))

end Inv08.MainClone
