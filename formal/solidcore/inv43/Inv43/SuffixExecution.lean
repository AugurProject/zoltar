import Inv43.StoreShape
import Inv43.CheckedChunkInput

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
open Inv43Creation Inv43Creation.CheckedEntry

namespace Inv43StoreSuffix

private theorem pureBind {α β : Type} (x : α) (next : α → SolI β) :
    pure x >>= next = next x := rfl

private theorem requestBind {α β : Type} (q : Query) (k : Answer q → SolI α)
    (next : α → SolI β) :
    (.request q k : SolI α) >>= next = .request q (fun a => k a >>= next) := rfl

private theorem caughtRequest {α : Type} (q : Query) (k : Answer q → SolI α) :
    SolI.caught (.request q k) = .request q (fun a => (k a).caught) := rfl

private theorem caughtPure {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

theorem encodeBuffer (fuel : Nat) (c : Context) (r : Runtime) (name : String) (id : Nat)
    (payload : List UInt8)
    (binding : r.lookupLocal? name = some (.memoryRef id))
    (memory : r.loadMemory? id = some (bytesValue payload)) :
    Expr.evalFuel (fuel+3) c r (.abiEncode [.bytesCalldata] [.var name]) =
      pure (.bytes (encodedPayload payload), r) := by
  have storage : r.lookupStorageBase? name = none := by simp [Runtime.lookupStorageBase?, binding]
  have read : Expr.evalFuel (fuel+1) c r (.var name) = pure (bytesValue payload, r) := by
    rw [Expr.evalFuel, storage, binding]
    simp only [Runtime.derefMemoryValue, memory]
    rfl
  have materialize : r.materializeForValueUseList c [bytesValue payload] = .ok [bytesValue payload] := by
    unfold Runtime.materializeForValueUseList Runtime.materializeForValueUse bytesValue
    rw [Runtime.materializeForValueUseFuel] <;> first | rfl | simp
  rw [Expr.abiEncode, Expr.evalFuel]
  simp only [Expr.evalListFuel, read, pureBind]
  rw [show (liftM (r.materializeForValueUseList c [bytesValue payload]) : SolI (List Value)) =
    pure [bytesValue payload] by rw [materialize]; rfl]
  simp only [pureBind, encodesPayload]

theorem createBuffer (fuel : Nat) (c : Context) (r : Runtime) (name : String) (id : Nat)
    (payload : List UInt8)
    (binding : r.lookupLocal? name = some (.memoryRef id))
    (memory : r.loadMemory? id = some (bytesValue payload)) :
    Expr.evalFuel (fuel+4) c r (createFrom name) =
      Expr.evalFuel (fuel+4) c r (creation (encodedPayload payload)) := by
  rw [createFrom, creation]
  conv_lhs => rw [Expr.evalFuel]
  conv_rhs => rw [Expr.evalFuel]
  have zero : (liftM (Value.word (normWord 0)).expectWord : SolI Word) = pure 0 := rfl
  have word : Expr.evalFuel (fuel+3) c r (.word 0) = pure (.word (normWord 0), r) := by
    rw [Expr.evalFuel]
  have literal : Expr.evalFuel (fuel+3) c r (.byteArray (encodedPayload payload)) =
      pure (.bytes ((encodedPayload payload).map normByte), r) := by rw [Expr.evalFuel]
  have raw : isRawCreateName "CreationCodeChunk" = false := by decide
  have normTwice (bs : List Byte) : (bs.map normByte).map normByte = bs.map normByte := by
    induction bs with
    | nil => rfl
    | cons b rest ih => simp [normByte, SolidCore.Solidity.Shared.Account.byte, ih]
  simp only [word, literal, zero, pureBind, encodeBuffer fuel c r name id payload binding memory,
    raw, Bool.false_eq_true, ite_false, Value.asBytes?, normTwice]

/-- At the cut immediately following the copy block, the two destination
    references are in the body frame and the named returns in the entry frame. -/
def reachedLocals (src left right : Nat) (half a b : Word) : LocalEnv :=
  [[("second", .memoryRef right), ("first", .memoryRef left), ("firstLength", .word half)],
   [], [("creationCode", .memoryRef src), ("firstChunk", .word a), ("secondChunk", .word b)]]

def withOutputs (r : Runtime) (src left right : Nat) (half a b : Word) : Runtime :=
  { r with locals := reachedLocals src left right half a b }

theorem assignBuffer (fuel : Nat) (table : FunctionTable) (c : Context) (r : Runtime)
    (src left right : Nat) (half a b : Word) (payload : List UInt8) (second : Bool)
    (frame : r.locals = reachedLocals src left right half a b)
    (memory : r.loadMemory? (if second then right else left) = some (bytesValue payload)) :
    let name := if second then "second" else "first"
    let output := if second then "secondChunk" else "firstChunk"
    let args := (encodedPayload payload).map normByte
    Stmt.eval (fuel+1) table c r (put output name) =
      .request (.external (snapshotWorld c r.state) (.create (chunkRequest c args))) (fun answer => do
        match ← (reply c r args answer).caught with
        | .ok (.word address, next) =>
          pure (.normal (withOutputs next src left right half
            (if second then a else address) (if second then address else b)))
        | .ok _ => pure (.reverted r RevertData.typeMismatch)
        | .error e => pure (.reverted r e)) := by
  dsimp only
  have binding : r.lookupLocal? (if second then "second" else "first") =
      some (.memoryRef (if second then right else left)) := by
    unfold Runtime.lookupLocal?
    rw [frame]
    cases second <;> rfl
  have ref : (LValue.var (if second then "secondChunk" else "firstChunk")).wantsMemoryRefRhs r = false := by
    unfold LValue.wantsMemoryRefRhs Runtime.lookupMemoryRef? Runtime.lookupLocal?
    rw [frame]
    cases second <;> rfl
  rw [put, Stmt.eval]
  simp only [ref, Bool.false_eq_true, ite_false]
  have exprEq : Expr.eval c r (createFrom (if second then "second" else "first")) =
      Expr.evalFuel (0+4) c r (creation (encodedPayload payload)) := by
    unfold Expr.eval
    change Expr.evalFuel (0+4) c r (createFrom (if second then "second" else "first")) = _
    exact createBuffer _ _ _ _ _ _ binding memory
  rw [exprEq, show (0+4 : Nat) = 2+2 from rfl, creationTree]
  dsimp only [createFrom]
  erw [caughtRequest, requestBind]
  congr 1
  funext answer
  unfold reply
  split
  next =>
    simp only [caughtPure, pureBind]
    cases r
    simp only at frame
    subst_vars
    cases second <;>
      simp only [Bool.false_eq_true, ite_false, ite_true, LValue.resolveWithRuntime, LValue.toExpr,
        Expr.resolveLValue, Expr.resolveLValueFuel] <;>
      simp [Runtime.lookupStorageBase?, Runtime.lookupLocal?, resumed, Runtime.recordExternalInteraction,
        reachedLocals, LocalEnv.lookup?, Frame.lookup?, caughtPure, pureBind, ResolvedLValue.write,
        Runtime.assignLocal?, LocalEnv.assign?, Frame.assign?, Value.coerceLike?, withOutputs]
  next => rfl

end Inv43StoreSuffix
