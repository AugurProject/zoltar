import Inv43.ChunkABI
import Inv43.HalfBound
import Inv43.StoreLoad

open SolidCore.Solidity.Source EvmCompiler.Simulation
open SolidCore.Solidity.TypeCheck (CheckedInput CheckedContract)
open Inv43Creation Inv43Creation.CheckedEntry Inv43StoreSuffix Inv43StoreLoad

namespace Inv43NamedRuntime

abbrev reachedRequest (c : Context) (half : List UInt8) : CreateRequest :=
  chunkRequest c ((encodedPayload half).map normByte)

private def namedContract (name : String) : Option CheckedContract := do
  let program ← CheckedInput.program? Inv43MergedStore.importedSourceUnit
  program.contract? name

/-- The request supplies the name, ABI input, sender and value. The checked
    merged program supplies the signature and the executable constructor. -/
def invoke (base : Context) (initial : State) (request : CreateRequest) :
    Option (SolI CallResult) := do
  let (name, data) ← decodeCreationInitCode? request.initCode
  let contract ← namedContract name
  let fn ← contract.program.constructorFunctionFor? contract.decl
  let args ← (abiDecodeValuesWithCleanupsExcept?
    (fn.params.map (·.ty)) fn.paramAbiCleanups data).toOption
  contract.constructWithContextTree 3 base initial
    (addressToWord request.creator) (u256ToWord request.value) args

/-- Collect the constructor's returned image from a completed execution.
    The image is still in the source execution state. -/
def collectedImage (code : SolI CallResult) : SolI (Option ByteArray) :=
  (fun
    | .returned state _ => state.constructorOutput?.map bytesToByteArray
    | .reverted _ _ => none) <$> code

private theorem invokeReached (c base : Context) (initial : State) (half : List UInt8)
    (fits : 128 + (((half.length + 31) / 32) * 32 + 32) ≤ 0xffffffffffffffff) :
    (invoke base initial (reachedRequest c half)).map collectedImage =
      some (pure (some (0 :: half).toByteArray)) := by
  obtain ⟨header, decoded⟩ := Inv43ChunkABI.recoverReachedChunkArgument c half fits
  have selected := selectedCarrier
  unfold invoke
  simp only [reachedRequest, header, Bind.bind, Option.bind]
  change ((carrierContract?.bind fun contract => do
    let fn ← contract.program.constructorFunctionFor? contract.decl
    let args ← (abiDecodeValuesWithCleanupsExcept?
      (fn.params.map (·.ty)) fn.paramAbiCleanups (encodedPayload half)).toOption
    contract.constructWithContextTree 3 base initial
      (addressToWord (reachedRequest c half).creator) (u256ToWord (reachedRequest c half).value)
      args)).map collectedImage = _
  cases hc : carrierContract? with
  | none => simp [hc] at selected
  | some contract =>
    have hfn : contract.program.constructorFunctionFor? contract.decl = some constructor := by
      simpa only [hc, Option.bind_some] using selected
    have hargs : (abiDecodeValuesWithCleanupsExcept?
        (constructor.params.map (·.ty)) constructor.paramAbiCleanups
        (encodedPayload half)).toOption = some [bytesValue half] := by
      simpa only [header, Bind.bind, Option.bind] using decoded
    simp only [hfn, Bind.bind, Option.bind, hargs]
    have zero : u256ToWord (reachedRequest c half).value = 0 := rfl
    rw [zero, checkedCallOf contract hfn]
    change some (pure (some (carrierCode half)) : SolI (Option ByteArray)) = _
    rw [carrierCode_eq]

theorem splitImages (c base : Context) (leftState rightState : State)
    (payload : List UInt8) (bounded : payload.length ≤ 49150) :
    let k := payload.length / 2
    let left := payload.take k
    let right := payload.drop k
    (invoke base leftState (reachedRequest c left)).map collectedImage =
      some (pure (some (0 :: left).toByteArray)) ∧
    (invoke base rightState (reachedRequest c right)).map collectedImage =
      some (pure (some (0 :: right).toByteArray)) := by
  obtain ⟨leftFits, rightFits⟩ := Inv43DecoderBounds.halfAllocations payload bounded
  exact ⟨invokeReached c base leftState _ leftFits, invokeReached c base rightState _ rightFits⟩

private theorem pureBind {α β : Type} (x : α) (next : α → SolI β) :
    pure x >>= next = next x := rfl

private theorem requestBind {α β : Type} (q : Query) (k : Answer q → SolI α)
    (next : α → SolI β) :
    (.request q k : SolI α) >>= next = .request q (fun a => k a >>= next) := rfl

private theorem caughtPure {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

private theorem suffixRequests (f : Nat) (t : FunctionTable) (c : Context) (cut : Runtime)
    (k : Nat) (left right : List UInt8)
    (locals : cut.locals = reachedLocals 0 1 2 k 0 0)
    (leftReached : cut.loadMemory? 1 = some (bytesValue left))
    (rightReached : cut.loadMemory? 2 = some (bytesValue right)) :
    ∃ next : CreateResponse → SolI Result,
      Stmt.evalList (f+1) t c cut suffix =
        .request (.external (snapshotWorld c cut.state) (.create (reachedRequest c left))) next ∧
      ∀ first : CreateResponse, first.address.toNat ≠ 0 →
        ∃ finish : CreateResponse → SolI Result,
          next first =
            .request (.external first.postWorld (.create (reachedRequest c right))) finish := by
  unfold suffix
  rw [Stmt.evalList]
  have firstAssignment := assignBuffer f t c cut 0 1 2 k 0 0 left false locals leftReached
  simp only [Bool.false_eq_true, ite_false] at firstAssignment
  rw [firstAssignment, requestBind]
  refine ⟨_, rfl, ?_⟩
  intro first nonzero
  rw [replySuccess c cut _ first nonzero, caughtPure, pureBind, pureBind]
  let mid := withOutputs (resumed c cut ((encodedPayload left).map normByte) first)
    0 1 2 k (u256ToWord first.address) 0
  change ∃ finish, Stmt.evalList (f+1) t c mid [put "secondChunk" "second"] =
    .request (.external first.postWorld (.create (reachedRequest c right))) finish
  rw [Stmt.evalList]
  have secondAssignment := assignBuffer f t c mid 0 1 2 k (u256ToWord first.address) 0
    right true rfl rightReached
  simp only [ite_true] at secondAssignment
  rw [secondAssignment, requestBind]
  exact ⟨_, rfl⟩

private theorem evalListAppend (fuel : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (xs ys : List Stmt) :
    Stmt.evalList fuel t c r (xs ++ ys) =
      (Stmt.evalList fuel t c r xs >>= fun
        | .normal q => Stmt.evalList fuel t c q ys
        | other => pure other) := by
  induction xs generalizing r with
  | nil => simp only [List.nil_append, Stmt.evalList, pureBind]
  | cons s xs ih =>
    rw [List.cons_append, Stmt.evalList, Stmt.evalList]
    simp only [Bind.bind, Interaction.bind_assoc]
    congr 1
    funext result
    cases result <;> simp only [ih] <;> rfl

private theorem localizes (c : Context) (state : SolidCore.Solidity.Source.State) (payload : List UInt8) :
    (storeEntry c state payload).pushScope.localizeMemoryLocal .bytesCalldata "creationCode" =
      some (localized c state payload) := by rfl

private theorem evalBlock (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (ss : List Stmt) :
    (Stmt.block ss).eval (f+1) t c r = (do
      let result ← Stmt.evalList f t c r.pushScope ss
      pure (result.mapRuntime Runtime.popScope)) := by rw [Stmt.eval]

private theorem evalCons (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (s : Stmt) (rest : List Stmt) :
    Stmt.evalList f t c r (s :: rest) = (do
      match ← s.eval f t c r with
      | .normal q => Stmt.evalList f t c q rest
      | result => pure result) := by
  rw [Stmt.evalList]
  rfl

private theorem bodySplice (f : Nat) (t : FunctionTable) (c : Context)
    (state : SolidCore.Solidity.Source.State) (payload : List UInt8) (cut : Runtime)
    (run : Stmt.evalList (f+1) t c (localized c state payload).pushScope storePrefix =
      pure (.normal cut)) :
    Stmt.eval (f+3) t c (storeEntry c state payload) body =
      ((fun res => res.mapRuntime (fun r => r.popScope.popScope)) <$>
        Stmt.evalList (f+1) t c cut suffix) := by
  have localizeStep : (Stmt.memoryLocalize .bytesCalldata "creationCode").eval (f+2) t c
      (storeEntry c state payload).pushScope = pure (.normal (localized c state payload)) := by
    rw [Stmt.eval]
    change (match (storeEntry c state payload).pushScope.localizeMemoryLocal .bytesCalldata "creationCode" with
      | some r => pure (Result.normal r)
      | none => pure (Result.reverted (storeEntry c state payload).pushScope .typeMismatch)) = _
    rw [localizes]
  have skipStep : Stmt.skip.eval (f+2) t c (localized c state payload) =
      pure (.normal (localized c state payload)) := by rw [Stmt.eval]
  have nil (r : Runtime) : Stmt.evalList (f+2) t c r [] = pure (.normal r) := by
    rw [Stmt.evalList]
  simp only [body, evalBlock, evalCons, localizeStep, skipStep, pureBind, evalListAppend, run, nil]
  simp only [Bind.bind, Functor.map, Interaction.map, Interaction.bind_assoc]
  congr 1
  funext result
  cases result <;> rfl

private theorem checkedEntrySplice (f : Nat) (contract : CheckedContract)
    (selected : contract.coreFunction? storeName = some store) (c : Context)
    (state : State) (payload : List UInt8) (cut : Runtime) (zeroValue : c.value = 0)
    (run : Stmt.evalList (f+1) contract.core.table c (localized c state payload).pushScope storePrefix =
      pure (.normal cut)) :
    contract.callFunctionWithContextTree (f+3) storeName c state [bytesValue payload] =
      some (store.callBodyResult state <$>
        ((fun res => res.mapRuntime (fun r => r.popScope.popScope)) <$>
          Stmt.evalList (f+1) contract.core.table c cut suffix)) := by
  rw [CheckedContract.callFunctionWithContextTree, selected]
  change store.call (f+3) contract.core.table c state [bytesValue payload] = _
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  have accepts : store.acceptsValue c.value = true := by rw [zeroValue]; rfl
  have binds : store.initialFrame? [bytesValue payload] = some (frame payload) := by
    simp [store, FunctionDef.initialFrame?, FunctionDef.returnDefaultBindings,
      BindingDecl.bindArgs?, BindingDecl.bindArg?, BindingDecl.defaultBinding,
      outputs, Ty.coerceValue?, Ty.defaultValue, frame, bytesValue]
  simp only [accepts, ite_true, binds]
  change some (store.callBodyResult state <$>
    Stmt.eval (f+3) contract.core.table c (storeEntry c state payload) body) = _
  rw [bodySplice f contract.core.table c state payload cut run]

/-- Starting at the merged checked store entry, both emitted requests
    carry enough information to run the selected constructor to collection.
    The second suspension is reached when the first reply exposes an address. -/
theorem reachedSplitImages (f : Nat) (c base : Context)
    (state : State) (payload : List UInt8) (zeroValue : c.value = 0)
    (nonempty : 0 < payload.length) (bounded : payload.length ≤ 49150)
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit →
      payload.length - payload.length / 2 ≤ limit)
    (enough : sufficientFuel payload.length ≤ f + 2) :
    let k := payload.length / 2
    let left := payload.take k
    let right := payload.drop k
    ∃ contract : CheckedContract, ∃ cut : Runtime, ∃ next : CreateResponse → SolI CallResult,
      storeContract? = some contract ∧
      contract.coreFunction? storeName = some store ∧
      Stmt.evalList (f+1) contract.core.table c (localized c state payload).pushScope storePrefix =
        pure (.normal cut) ∧
      contract.callFunctionWithContextTree (f+3) storeName c state [bytesValue payload] =
        some (.request (.external (snapshotWorld c cut.state) (.create (reachedRequest c left))) next) ∧
      (∀ initial : State,
        (invoke base initial (reachedRequest c left)).map collectedImage =
          some (pure (some (0 :: left).toByteArray))) ∧
      (∀ first : CreateResponse, first.address.toNat ≠ 0 →
        ∃ finish : CreateResponse → SolI CallResult,
          next first =
            .request (.external first.postWorld (.create (reachedRequest c right))) finish ∧
          ∀ initial : State,
            (invoke base initial (reachedRequest c right)).map collectedImage =
              some (pure (some (0 :: right).toByteArray))) := by
  dsimp only
  have selected := selectedStore
  unfold selectedStore? at selected
  cases hc : storeContract? with
  | none => simp [hc] at selected
  | some contract =>
    rw [hc] at selected
    change contract.coreFunction? storeName = some store at selected
    let bs := payload.map UInt8.toNat
    have length : bs.length = payload.length := List.length_map _
    have byteRange : ∀ b ∈ bs, b < 256 := by
      intro b hb
      obtain ⟨byte, _, rfl⟩ := List.mem_map.mp hb
      exact byte.toFin.isLt
    obtain ⟨cut, run, locals, leftMem, rightMem, _⟩ :=
      prefixWithFrame (f+1) contract.core.table c (localized c state payload).pushScope 0 bs
        (by simpa only [length] using nonempty) (by simpa only [length] using bounded)
        byteRange (by change 0 < 1; decide) (by rfl)
        (Inv43Copy.loadOverwritten (storeEntry c state payload).pushScope 0 bs)
        (by simpa only [length] using allowed)
        (by simpa only [length, Nat.add_assoc] using enough)
    have exactFrame : cut.locals = reachedLocals 0 1 2 (payload.length / 2) 0 0 := by
      rw [locals, length]
      rfl
    -- The localized runtime allocates from memory slot 1.
    have nextMemory : (localized c state payload).pushScope.nextMemory = 1 := rfl
    have leftReached : cut.loadMemory? 1 = some (bytesValue (payload.take (payload.length / 2))) := by
      simpa only [length, bytesValue, bs, List.map_take, nextMemory] using leftMem
    have rightReached : cut.loadMemory? 2 = some (bytesValue (payload.drop (payload.length / 2))) := by
      simpa only [length, bytesValue, bs, List.map_drop, nextMemory] using rightMem
    obtain ⟨next, firstRequest, secondRequest⟩ :=
      suffixRequests f contract.core.table c cut _ _ _ exactFrame leftReached rightReached
    let collect := fun tree : SolI Result => store.callBodyResult state <$>
      ((fun res => res.mapRuntime (fun r => r.popScope.popScope)) <$> tree)
    refine ⟨contract, cut, fun first => collect (next first), rfl, selected, run, ?_, ?_, ?_⟩
    · rw [checkedEntrySplice f contract selected c state payload cut zeroValue run, firstRequest]
      rfl
    · intro initial
      exact (splitImages c base initial initial payload bounded).1
    · intro first nonzero
      obtain ⟨finish, reached⟩ := secondRequest first nonzero
      refine ⟨fun second => collect (finish second), ?_, ?_⟩
      · change collect (next first) = _
        rw [reached]
        rfl
      · intro initial
        exact (splitImages c base initial initial payload bounded).2

#print axioms reachedSplitImages

end Inv43NamedRuntime
