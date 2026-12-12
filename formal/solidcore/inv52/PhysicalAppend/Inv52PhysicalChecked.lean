import Inv52Physical
import Inv52ProbeInput

namespace Inv52.Physical
open SolidCore.Solidity.Source
open SolidCore.Solidity.Shared (norm)
open EvmCompiler.Simulation (Interaction)

set_option maxHeartbeats 300000
set_option maxRecDepth 16384

def nodeLayout : StorageLayout := .struct [
  .packedScalar timestampOffset timestampBytes false .uint256,
  .packedScalar sizeOffset sizeBytes false .uint256,
  .packedScalar leftOffset leftBytes false .uint256,
  .packedScalar rightOffset rightBytes false .uint256,
  .packedScalar nextOffset nextBytes false .uint256,
  .packedScalar valueOffset valueBytes false .uint256]

def storeLayout : StorageLayout := .struct [
  .packedScalar lastIdOffset lastIdBytes false .uint256, .mapping .uint256 nodeLayout]

def encode (n : Node) : Value :=
  .tuple [.word n.timestamp, .word n.size, .word n.left, .word n.right, .word n.next, .word n.value]

def counterPath (base : Word) : ResolvedLValue := .storageSlotPath base storeLayout [.word 0]

def rowPath (base id : Word) : ResolvedLValue :=
  .storageSlotPath base storeLayout [.word 1, .word id]

private theorem norm_small {n : Nat} (h : n < 2 ^ 256) : norm n = n :=
  Nat.mod_eq_of_lt h

private theorem slot_step (a b : Nat) : norm (norm a + b) = norm (a + b) :=
  Nat.mod_add_mod _ _ _

private theorem counter_target (ctx : Context) (rt : Runtime) (base : Word) :
    rt.resolveStorageBasePath ctx (.slot base storeLayout) [.word 0] =
      .ok (counterCell base, .packedScalar lastIdOffset lastIdBytes false .uint256) := by
  simp [Runtime.resolveStorageBasePath, Runtime.storageBaseAnchor, Bind.bind, Except.bind,
      storeLayout, State.resolveStoragePathSlot, Value.expectWord,
      structFieldStorageSlot?, StorageLayouts.fieldOffsetAndLayout?,
      StorageLayouts.fieldOffsetAndLayoutFrom?, StorageLayout.cursorStep,
      normWord, slot_step, show norm (norm 0) = 0 by decide, counterCell, lastIdSlot]

theorem counter_write (ctx : Context) (rt : Runtime) (base id : Word)
    (hid : id < 2^256) :
    (counterPath base).write ctx rt (.word id) =
      .ok { rt with state := writeCount rt.state base id } := by
  change (do
    let val ← rt.storageMaterializedValue (.word id)
    let (slot, layout) ← rt.resolveStorageBasePath ctx (.slot base storeLayout) [.word 0]
    let state ← rt.state.storeStorageLayoutAtWithDeepClear slot layout val
    pure { rt with state }) = _
  rw [show rt.storageMaterializedValue (.word id) = .ok (.word id) by
    simp [Runtime.storageMaterializedValue, Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel]]
  simp only [Except.bind, Bind.bind, counter_target]
  change Except.ok { rt with state := (patch rt.state (counterCell base)
    lastIdOffset lastIdBytes (norm id)) } = _
  rw [norm_small hid]
  rfl

private theorem packed_step (state : State) (slot offset bytes value : Word)
    (bound : value < 2^256) :
    State.storeStorageLayoutAtWithDeepClearFuelMode true 1 state slot
      (.packedScalar offset bytes false .uint256) (.word value) =
      .ok (patch state slot offset bytes value) := by
  simp [State.storeStorageLayoutAtWithDeepClearFuelMode, State.storeStorageLayoutAt,
    coerceStorageWordAs, Value.forceAbiLazy, Ty.coerceValue?, Value.asStorageWord?,
    Bind.bind, Except.bind, norm_small bound, patch]

private theorem full_patch (state : State) (slot value : Word) (bound : value < 2^256) :
    patch state slot 0 32 value = state.storeSlot slot value := by
  have replaced : wordReplaceBitRange 0 256 (state.loadSlot slot) value = value := by
    simp [wordReplaceBitRange, norm, SolidCore.Solidity.Shared.wordModulus,
      show EvmYul.UInt256.size = 2^256 from rfl]
    exact bound
  simp [patch, replaced]

private def cursorWrite (hash : Word) (acc : State × StorageLayoutCursor)
    (pair : StorageLayout × Value) : Except RevertData (State × StorageLayoutCursor) := do
  let (offset, cursor) := StorageLayout.cursorStep acc.2 pair.1
  let state ← State.storeStorageLayoutAtWithDeepClearFuelMode true 1
    acc.1 (norm (hash + offset)) pair.1 pair.2
  pure (state, cursor)

private theorem layout_fields (state : State) (hash : Word) (n : Node) :
    state.storeStorageLayoutAtWithDeepClear hash nodeLayout (encode n) =
      (do
        let result ← [(StorageLayout.packedScalar 0 6 false .uint256, Value.word n.timestamp),
          (.packedScalar 6 6 false .uint256, .word n.size),
          (.packedScalar 12 8 false .uint256, .word n.left),
          (.packedScalar 20 8 false .uint256, .word n.right),
          (.packedScalar 0 8 false .uint256, .word n.next),
          (.packedScalar 0 32 false .uint256, .word n.value)].foldlM
            (cursorWrite hash) (state, { slot := 0, offset := 0 })
        pure result.1) := by
  have depth : nodeLayout.clearDepth = 2 := by decide
  unfold State.storeStorageLayoutAtWithDeepClear
  rw [depth]
  unfold nodeLayout encode
  rw [State.storeStorageLayoutAtWithDeepClearFuelMode]
  have normalize (offset : Nat) :
      normWord (norm hash + offset) = norm (hash + offset) := slot_step hash offset
  simp only [normalize]
  rfl

private theorem foldPacked (state : State) (hash offset bytes slot value : Word)
    (cursor next : StorageLayoutCursor) (rest : List (StorageLayout × Value))
    (position : StorageLayout.cursorStep cursor (.packedScalar offset bytes false .uint256) =
      (slot, next))
    (bound : value < 2^256) :
    ((.packedScalar offset bytes false .uint256, .word value) :: rest).foldlM
        (cursorWrite hash) (state, cursor) =
      rest.foldlM (cursorWrite hash)
        (patch state (norm (hash + slot)) offset bytes value, next) := by
  simp [List.foldlM_cons, cursorWrite, position, packed_step _ _ _ _ _ bound,
    Bind.bind, Except.bind, Pure.pure, Except.pure]

private theorem layout_row_write (state : State) (hash : Word) (n : Node)
    (ht : n.timestamp < 2^256) (hs : n.size < 2^256) (hl : n.left < 2^256)
    (hr : n.right < 2^256) (hn : n.next < 2^256) (hv : n.value < 2^256) :
    state.storeStorageLayoutAtWithDeepClear hash nodeLayout (encode n) =
      .ok (writeRowWith state (fun slot => norm (hash + slot)) n) := by
  rw [layout_fields]
  rw [foldPacked _ _ _ _ 0 _ _ ⟨0, 6⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) ht]
  rw [foldPacked _ _ _ _ 0 _ _ ⟨0, 12⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) hs]
  rw [foldPacked _ _ _ _ 0 _ _ ⟨0, 20⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) hl]
  rw [foldPacked _ _ _ _ 0 _ _ ⟨0, 28⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) hr]
  rw [foldPacked _ _ _ _ 1 _ _ ⟨1, 8⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) hn]
  rw [foldPacked _ _ _ _ 2 _ _ ⟨3, 0⟩ _ (by simp [StorageLayout.cursorStep, wordBytes]) hv]
  rw [full_patch _ _ _ hv]
  rfl

theorem row_write (ctx : Context) (rt : Runtime) (base id : Word) (n : Node)
    (hid : id < 2^256)
    (ht : n.timestamp < 2^256) (hs : n.size < 2^256) (hl : n.left < 2^256)
    (hr : n.right < 2^256) (hn : n.next < 2^256) (hv : n.value < 2^256) :
    (rowPath base id).write ctx rt (encode n) =
      .ok { rt with state := writeRow rt.state base id n } := by
  have target : rt.resolveStorageBasePath ctx (.slot base storeLayout) [.word 1, .word id] =
      .ok (mappingStorageSlot (mappingCell base) id, nodeLayout) := by
    simp [Runtime.resolveStorageBasePath, Runtime.storageBaseAnchor, Bind.bind, Except.bind,
      storeLayout, State.resolveStoragePathSlot, Value.expectWord,
      structFieldStorageSlot?, StorageLayouts.fieldOffsetAndLayout?,
      StorageLayouts.fieldOffsetAndLayoutFrom?, StorageLayout.cursorStep, StorageLayoutCursor.align,
      lastIdOffset, lastIdBytes, wordBytes, normWord, slot_step, mappingCell, nodesSlot]
    change (match mappingStorageSlotForKey (norm (base + 1)) .uint256 (.word id) with
      | .ok slot => Except.ok (slot, nodeLayout)
      | .error err => Except.error err) = _
    rw [show mappingStorageSlotForKey (norm (base + 1)) .uint256 (.word id) =
      .ok (mappingStorageSlot (norm (base + 1)) (norm id)) from rfl]
    rw [norm_small hid]
  change (do
    let val ← rt.storageMaterializedValue (encode n)
    let (slot, layout) ← rt.resolveStorageBasePath ctx (.slot base storeLayout) [.word 1, .word id]
    let state ← rt.state.storeStorageLayoutAtWithDeepClear slot layout val
    pure { rt with state }) = _
  have material : rt.storageMaterializedValue (encode n) = .ok (encode n) := by
    simp [Runtime.storageMaterializedValue, Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel, Runtime.derefMemoryValuesWithFuel, encode,
      Bind.bind, Except.bind]
  rw [material]
  change (do
    let (slot, layout) ← rt.resolveStorageBasePath ctx (.slot base storeLayout) [.word 1, .word id]
    let state ← rt.state.storeStorageLayoutAtWithDeepClear slot layout (encode n)
    pure { rt with state }) = _
  rw [target]
  simp only [Bind.bind, Except.bind, Pure.pure, Except.pure, layout_row_write _ _ _ ht hs hl hr hn hv]
  rfl

/-- The resolved writer suffix uses the interpreter's actual packed storage
    backend. Successful write results are constructed by the theorem. -/
def writeTail (ctx : Context) (rt : Runtime) (base id : Word) (n : Node) :
    Except RevertData Runtime := do
  let rt ← (counterPath base).write ctx rt (.word id)
  (rowPath base id).write ctx rt (encode n)

theorem checked_writes_refine (ctx : Context) (rt : Runtime)
    {base s t head timestamp value}
    (rep : Represents rt.state base s) (valid : Valid s) (parent : head ≤ s.lastId)
    (ht : timestamp < 2^48) (hv : value < 2^256)
    (success : append s head timestamp value = some t)
    (apart : Separated base (s.lastId + 1)) :
    ∃ after, writeTail ctx rt base (s.lastId + 1) (newNode s head timestamp value) = .ok after ∧
      execute rt.state base head timestamp value = some (s.lastId + 1, after.state) ∧
      Represents after.state base t ∧
      (∀ old deadline, old ≤ s.lastId →
        ceiling (view after.state base) old deadline = ceiling (view rt.state base) old deadline) := by
  let n := newNode s head timestamp value
  let id := s.lastId + 1
  obtain ⟨hb, hi⟩ := append_bounds success
  obtain ⟨hl, hr, hn⟩ := newNode_links valid parent (timestamp := timestamp) (value := value)
  have time : n.timestamp = timestamp := by simp [n, newNode]; split <;> rfl
  have valueBound : n.value < 2^256 := by simpa [n, newNode_value] using hv
  have computed :
      execute rt.state base head timestamp value =
        some (id, writeRow (writeCount rt.state base id) base id n) := by
    rw [execute_model]
    have observed : view rt.state base = s := by
      exact view_eq rep valid
    rw [observed, success]
    rfl
  have post := written_represents rep valid parent ht hv success apart
  have hiWord : id < 2^256 := Nat.lt_trans hi (by decide)
  have timestampWord : n.timestamp < 2^256 := Nat.lt_trans (time ▸ ht) (by decide)
  have sizeWord : n.size < 2^256 := Nat.lt_trans hb (by decide)
  have leftWord : n.left < 2^256 := Nat.lt_trans hl hiWord
  have rightWord : n.right < 2^256 := Nat.lt_trans hr hiWord
  have nextWord : n.next < 2^256 := Nat.lt_trans hn hiWord
  have writes : writeTail ctx rt base id n =
      .ok { rt with state := writeRow (writeCount rt.state base id) base id n } := by
    unfold writeTail
    rw [counter_write ctx rt base id hiWord]
    exact row_write _ _ _ _ _ hiWord timestampWord sizeWord leftWord rightWord nextWord valueBound
  refine ⟨{ rt with state := writeRow (writeCount rt.state base id) base id n },
    writes, computed, post, ?_⟩
  intro old deadline ho
  rw [view_eq rep valid, view_eq post (append_valid valid parent success)]
  exact append_preserves_ceiling valid success ho

def allocateId : Stmt :=
  .assign (.var "id") (.incDec .add false (some (.uint 64)) (.index (.var "self") (.word 0)))

def storeNode : Stmt :=
  let field (name : String) (width : Nat) :=
    Expr.castOp .uintCast width (.castOp .uintCast width (.castOp .uintCleanup width (.var name)))
  .assign (.index (.index (.var "self") (.word 1)) (.castOp .uintCleanup 64 (.var "id")))
    (.tuple [field "timestamp" 48, field "size" 48, field "left" 64, field "right" 64,
      field "next" 64, .castOp .uintCleanup 256 (.castOp .uintCast 256 (.var "value"))])

def appendReturn : List BindingDecl := [{ name := "id", ty := .uint256 }]

private def checkedAppend : Option FunctionDef := do
  let .ok contract := SolidCore.Solidity.TypeCheck.CheckedInput.contract
      SolidCore.Solidity.Inv52ProbeInput.importedSourceUnit "HistoryProbe" | none
  contract.core.functions.find? fun fn =>
    fn.name.startsWith "__internal___library_SecurityPoolFrozenHistory_append("

/-- Extract the end of the innermost append block and its named return bindings. -/
def checkedSuffix : Option (List Stmt × List BindingDecl) := do
  let fn ← checkedAppend
  let .block body := fn.body | none
  let some (.block inner) := body.getLast? | none
  pure (inner.drop 8, fn.returns)

-- The three live scopes at the end of the checked prefix. The first alias is
-- irrelevant to the suffix, and the old named return word is overwritten.
def suffixLocals (base : Word) (n : Node) (first : Value) (head oldId : Word) :
    LocalEnv :=
  [[("size", .word n.size), ("next", .word n.next), ("right", .word n.right),
    ("left", .word n.left), ("first", first)],
   [],
   [("self", .storageSlotRef base storeLayout), ("head", .word head),
    ("timestamp", .word n.timestamp), ("value", .word n.value), ("id", .word oldId)]]

private theorem counter_read (ctx : Context) (rt : Runtime) (base : Word) :
    (counterPath base).read ctx rt = .ok (.word (count rt.state base)) := by
  simp [counterPath, ResolvedLValue.read, ResolvedLValue.readRaw, Runtime.loadStorageBasePath,
    counter_target, Bind.bind, Except.bind, State.loadStorageLayoutAt, State.loadStorageLayoutAtFuel, StorageLayout.depth,
    packedStorageValueFromWord?, Ty.storageValueFromWord?, count,
    Runtime.derefMemoryValue]

private theorem cast_word {bits word : Nat} (positive : 0 < bits) (width : bits ≤ 256)
    (bound : word < 2 ^ bits) : uintCast? bits (.word word) = .ok (.word word) := by
  have wide := Nat.lt_of_lt_of_le bound (Nat.pow_le_pow_right (by decide : 0 < 2) width)
  simp [uintCast?, Value.forceAbiLazy, Value.asStorageWord?, Bind.bind, Except.bind,
    positive, width, norm_small wide, Nat.mod_eq_of_lt bound]

private theorem clean_word {bits word : Nat} (checked : Bool)
    (positive : 0 < bits) (width : bits ≤ 256) (bound : word < 2 ^ bits) :
    uintCleanup? checked bits (.word word) = .ok (.word word) := by
  have wide := Nat.lt_of_lt_of_le bound (Nat.pow_le_pow_right (by decide : 0 < 2) width)
  simp [uintCleanup?, Value.forceAbiLazy, Value.asStorageWord?, Bind.bind, Except.bind,
    positive, width, norm_small wide, bound, cast_word positive width bound]

private theorem increment_counter (ctx : Context) (rt : Runtime) (base : Word)
    (bound : count rt.state base + 1 < 2^64) :
    (counterPath base).applyIncDecCleanup ctx rt .add false (.uint 64) =
      .ok (.word (count rt.state base + 1),
        { rt with state := writeCount rt.state base (count rt.state base + 1) }) := by
  have wide : count rt.state base + 1 < 2^256 := Nat.lt_trans bound (by decide)
  have old : count rt.state base < 2^256 := by omega
  have added : BinaryOp.apply ctx.checked .add (.word (count rt.state base)) (.word 1) =
      .ok (.word (count rt.state base + 1)) := by
    have noOverflow : ¬ wordModulus ≤ count rt.state base + 1 := Nat.not_le.mpr wide
    have sum : SolidCore.Solidity.Shared.addWord (count rt.state base) 1 =
        count rt.state base + 1 := by
      change norm (((norm (count rt.state base)) % 2^256 + (norm 1) % 2^256) % 2^256) = _
      rw [norm_small old, Nat.mod_eq_of_lt old, show norm 1 % 2^256 = 1 by decide,
        Nat.mod_eq_of_lt wide, norm_small wide]
    simp [BinaryOp.apply, BinaryOp.applyWord, checkedAdd, Bind.bind, Except.bind,
      Value.forceAbiLazy, BinaryOp.preservesFixedBytesWidth, norm_small old,
      show norm 1 = 1 by decide, noOverflow, sum]
  simp [ResolvedLValue.applyIncDecCleanup, counter_read, Value.oneLike?, added,
    ValueCleanup.apply, clean_word ctx.checked (by decide : 0 < 64) (by decide) bound,
    counter_write _ _ _ _ wide, Bind.bind, Except.bind]

private theorem lift_except {α : Type} (x : Except RevertData α) :
    (liftM x : SolI α) = SolI.ofExcept x := rfl

private theorem catch_done {α : Type} (x : α) (handler : SolidityFailure → SolI α) :
    tryCatch (Interaction.done (.ok x)) handler = Interaction.done (.ok x) := rfl

private theorem eval_allocate (ctx : Context) (table : FunctionTable) (fuel : Nat)
    (rt : Runtime) (base : Word) (n : Node) (first : Value) (head oldId : Word)
    (locals : rt.locals = suffixLocals base n first head oldId)
    (bound : count rt.state base + 1 < 2^64) :
    Stmt.eval (fuel + 1) table ctx rt allocateId =
      pure (.normal { rt with
        state := writeCount rt.state base (count rt.state base + 1)
        locals := suffixLocals base n first head (count rt.state base + 1) }) := by
  simp [allocateId, Stmt.eval, LValue.wantsMemoryRefRhs, Runtime.lookupMemoryRef?,
    Runtime.lookupStorageBase?, Runtime.lookupLocal?, locals, suffixLocals,
    LocalEnv.lookup?, Frame.lookup?, Expr.eval, Expr.orderFuel, Expr.evalFuel,
    Expr.resolveLValueFuel, normWord, show norm 0 = 0 by decide,
    show ResolvedLValue.storageSlotPath base storeLayout [.word 0] = counterPath base from rfl,
    increment_counter _ _ _ bound,
    Expr.resolveLValue, LValue.resolveWithRuntime, LValue.toExpr, ResolvedLValue.write,
    Runtime.assignLocal?, LocalEnv.assign?, Frame.assign?, Value.coerceLike?,
    SolI.caught, Bind.bind, Pure.pure, Functor.map, catch_done,
    Interaction.map, Interaction.pure, lift_except, SolI.ofExcept]

private theorem eval_storeNode (ctx : Context) (table : FunctionTable) (fuel : Nat)
    (rt : Runtime) (base : Word) (n : Node) (first : Value) (head id : Word)
    (locals : rt.locals = suffixLocals base n first head id)
    (hi : id < 2^64) (ht : n.timestamp < 2^48) (hs : n.size < 2^48)
    (hl : n.left < 2^64) (hr : n.right < 2^64) (hn : n.next < 2^64) (hv : n.value < 2^256) :
    Stmt.eval (fuel + 1) table ctx rt storeNode =
      pure (.normal { rt with state := writeRow rt.state base id n }) := by
  have cast48 {w} := @cast_word 48 w (by decide) (by decide)
  have cast64 {w} := @cast_word 64 w (by decide) (by decide)
  have cast256 {w} := @cast_word 256 w (by decide) (by decide)
  have clean48 {w} := @clean_word 48 w ctx.checked (by decide) (by decide)
  have clean64 {w} := @clean_word 64 w ctx.checked (by decide) (by decide)
  have clean256 {w} := @clean_word 256 w ctx.checked (by decide) (by decide)
  have wide64 : 2^64 ≤ 2^256 := by decide
  have wide48 : 2^48 ≤ 2^256 := by decide
  have write := row_write ctx rt base id n (Nat.lt_of_lt_of_le hi wide64)
    (Nat.lt_of_lt_of_le ht wide48) (Nat.lt_of_lt_of_le hs wide48)
    (Nat.lt_of_lt_of_le hl wide64) (Nat.lt_of_lt_of_le hr wide64)
    (Nat.lt_of_lt_of_le hn wide64) hv
  simp only [rowPath, encode] at write
  simp [storeNode, Stmt.eval, LValue.wantsMemoryRefRhs, Expr.hasStorageRoot,
    Expr.hasStorageRefRoot, Runtime.lookupStorageBase?, Runtime.lookupLocal?, locals,
    suffixLocals, LocalEnv.lookup?, Frame.lookup?, Expr.eval, Expr.orderFuel,
    Expr.listEvalFuel, Expr.evalFuel, Expr.evalTupleListFuel, Expr.memoryRefOrValueFuel,
    Expr.resolveLValueFuel, Expr.resolveLValue, LValue.resolveWithRuntime, LValue.toExpr,
    Runtime.derefMemoryValue, cast48 ht, cast48 hs, cast64 hl, cast64 hr, cast64 hn, cast256 hv,
    clean48 ht, clean48 hs, clean64 hl, clean64 hr, clean64 hn, clean64 hi, clean256 hv,
    SolI.caught, Bind.bind, Pure.pure, Functor.map, catch_done,
    Interaction.bind, Interaction.map, Interaction.pure,
    lift_except, SolI.ofExcept, normWord, show norm 1 = 1 by decide, write]

private theorem collect_id (rt : Runtime) (base : Word) (n : Node)
    (first : Value) (head id : Word)
    (locals : rt.locals = suffixLocals base n first head id) :
    collectReturnBindingsRef appendReturn rt.popScope.popScope = .ok [.word id] := by
  simp [collectReturnBindingsRef, collectReturnBindingsRef.collect, appendReturn,
    Runtime.popScope, Runtime.lookupLocal?, locals, suffixLocals,
    LocalEnv.lookup?, Frame.lookup?, Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel,
    Ty.coerceValue?, Bind.bind, Except.bind]

/-- At the checked prefix boundary, allocation derives the local and mapping key
    from the counter lane. The named return collection observes that same local. -/
theorem checked_suffix_refines (ctx : Context) (table : FunctionTable) (fuel : Nat)
    (rt : Runtime) {base s t head timestamp value} (first : Value) (oldId : Word)
    (rep : Represents rt.state base s) (valid : Valid s) (parent : head ≤ s.lastId)
    (ht : timestamp < 2^48) (hv : value < 2^256)
    (success : append s head timestamp value = some t)
    (apart : Separated base (s.lastId + 1))
    (locals : rt.locals = suffixLocals base (newNode s head timestamp value) first head oldId)
    (shape : checkedSuffix = some ([allocateId, storeNode], appendReturn)) :
    match checkedSuffix with
    | none => False
    | some (statements, returns) => ∃ after,
      Stmt.evalList (fuel + 1) table ctx rt statements = pure (.normal after) ∧
      after.lookupLocal? "id" = some (.word (s.lastId + 1)) ∧
      collectReturnBindingsRef returns after.popScope.popScope = .ok [.word (s.lastId + 1)] ∧
      writeTail ctx rt base (s.lastId + 1) (newNode s head timestamp value) =
        .ok { after with locals := rt.locals } ∧
      execute rt.state base head timestamp value = some (s.lastId + 1, after.state) ∧
      Represents after.state base t ∧
      (∀ old deadline, old ≤ s.lastId →
        ceiling (view after.state base) old deadline = ceiling (view rt.state base) old deadline) := by
  rw [shape]
  let n := newNode s head timestamp value
  let id := s.lastId + 1
  obtain ⟨hs, hi⟩ := append_bounds success
  obtain ⟨hl, hr, hn⟩ := newNode_links valid parent (timestamp := timestamp) (value := value)
  have time : n.timestamp = timestamp := by simp [n, newNode]; split <;> rfl
  have countBound : count rt.state base + 1 < 2^64 := by rw [rep.1]; exact hi
  let allocated : Runtime := { rt with
    state := writeCount rt.state base id
    locals := suffixLocals base n first head id }
  have alloc : Stmt.eval (fuel + 1) table ctx rt allocateId = pure (.normal allocated) := by
    simpa only [rep.1] using eval_allocate ctx table fuel rt base n first head oldId locals countBound
  let after : Runtime := { allocated with state := writeRow allocated.state base id n }
  have store : Stmt.eval (fuel + 1) table ctx allocated storeNode = pure (.normal after) :=
    eval_storeNode ctx table fuel allocated base n first head id rfl hi (time ▸ ht) hs
      (Nat.lt_trans hl hi) (Nat.lt_trans hr hi) (Nat.lt_trans hn hi)
      (by simpa [n, newNode_value] using hv)
  obtain ⟨written, writes, execution, represented, frame⟩ :=
    checked_writes_refine ctx rt rep valid parent ht hv success apart
  have correspondence : writeTail ctx rt base id n = .ok { after with locals := rt.locals } := by
    unfold writeTail
    rw [counter_write _ _ _ _ (Nat.lt_trans hi (by decide))]
    exact row_write _ _ _ _ _ (Nat.lt_trans hi (by decide))
      (Nat.lt_trans (time ▸ ht) (by decide)) (Nat.lt_trans hs (by decide))
      (Nat.lt_trans hl (Nat.lt_trans hi (by decide)))
      (Nat.lt_trans hr (Nat.lt_trans hi (by decide)))
      (Nat.lt_trans hn (Nat.lt_trans hi (by decide)))
      (by simpa [n, newNode_value] using hv)
  have writtenEq : written = { after with locals := rt.locals } :=
    Except.ok.inj (writes.symm.trans correspondence)
  rw [writtenEq] at execution represented frame
  have runs : Stmt.evalList (fuel + 1) table ctx rt [allocateId, storeNode] =
      pure (.normal after) := by
    rw [Stmt.evalList, alloc]
    change Stmt.evalList (fuel + 1) table ctx allocated [storeNode] = _
    rw [Stmt.evalList, store]
    change Stmt.evalList (fuel + 1) table ctx after [] = _
    rw [Stmt.evalList]
  have localId : after.lookupLocal? "id" = some (.word id) := rfl
  exact ⟨after, runs, localId, collect_id after base n first head id rfl,
    correspondence, execution, represented, frame⟩

-- Exercise the exact boundary used by the theorem before the full put call.
private def checkPrefix (fn : FunctionDef) (table : FunctionTable) (ctx : Context)
    (state : State) (head stamp val : Word) : IO Unit := do
  let .block body := fn.body | throw (IO.userError "Checked append has no outer block")
  let some (.block inner) := body.getLast?
    | throw (IO.userError "Checked append has no inner block")
  let some frame := fn.toInternal.initialFrame?
      [.storageSlotRef 0 storeLayout, .word head, .word stamp, .word val]
    | throw (IO.userError "Checked append frame setup failed")
  let entry : Runtime := { state, locals := [frame] }
  let .ok (.normal outer) := SolI.run ctx
      (Stmt.evalList 2000 table ctx entry.pushScope body.dropLast)
    | throw (IO.userError "Checked append outer prefix failed")
  let .ok (.normal boundary) := SolI.run ctx
      (Stmt.evalList 2000 table ctx outer.pushScope (inner.take 8))
    | throw (IO.userError "Checked append inner prefix failed")
  let some first := boundary.lookupLocal? "first"
    | throw (IO.userError "Checked append prefix lost its first-node alias")
  let expected := suffixLocals 0 (newNode (view state 0) head stamp val) first head 0
  unless reprStr boundary.locals == reprStr expected &&
      boundary.state.storage.toList == state.storage.toList do
    throw (IO.userError "Checked append prefix disagrees with suffix entry premises")

private def checkWords : IO Unit := do
  unless reprStr checkedSuffix == reprStr (some ([allocateId, storeNode], appendReturn)) do
    throw (IO.userError "Checked append suffix or its return bindings changed")
  let .ok contract := SolidCore.Solidity.TypeCheck.CheckedInput.contract
      SolidCore.Solidity.Inv52ProbeInput.importedSourceUnit "HistoryProbe"
    | throw (IO.userError "HistoryProbe did not type-check")
  let some history := contract.core.context.storageField? "history"
    | throw (IO.userError "Checked HistoryProbe has no history field")
  unless history.slot == 0 && history.layout? == some storeLayout do
    throw (IO.userError "Checked history layout disagrees with solc's relative layout")
  let some fn := checkedAppend | throw (IO.userError "Checked append function missing")
  -- Exercise the read-modify-write lanes with nonzero padding.
  let initial := State.empty.storeSlot (counterCell 0) (2^128)
  let initial := initial.storeSlot (nodeCell 0 1 0) (2^248)
  let mut state := initial.storeSlot (nodeCell 0 1 1) (2^128)
  for (head, stamp, val) in ([(0, 10, 101), (1, 20, 102), (2, 30, 103),
      (2, 25, 104), (3, 35, 105), (5, 40, 106), (6, 45, 107)] : List (Nat × Nat × Nat)) do
    let some (id, expected) := execute state 0 head stamp val
      | throw (IO.userError "Physical append fixture failed")
    checkPrefix fn contract.core.table contract.core.context state head stamp val
    let .ok (.returned actual [.word returned]) :=
        contract.callFunctionWithContext 2000 "put" contract.core.context state
          [.word head, .word stamp, .word val]
      | throw (IO.userError "Checked append fixture failed")
    unless returned == id do
      throw (IO.userError s!"Wrong allocated ID: {returned}, expected {id}")
    let keys := (actual.storage.toList ++ expected.storage.toList).map Prod.fst
    unless keys.all (fun key => actual.loadSlot key == expected.loadSlot key) do
      throw (IO.userError s!"Storage word mismatch after allocating {id}")
    state := actual
  IO.println "Checked append matched the physical storage words across both branches"

#eval checkWords

#print axioms counter_write
#print axioms row_write
#print axioms checked_writes_refine
#print axioms checked_suffix_refines
end Inv52.Physical
