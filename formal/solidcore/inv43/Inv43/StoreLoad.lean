import Inv43.PrefixFrame
import Inv43.Shape
import Inv43.SuffixTrace

open SolidCore.Solidity.Source EvmCompiler.Simulation EvmYul
open Inv43Creation Inv43Creation.CheckedEntry Inv43StoreSuffix
open SolidCore.Solidity.TypeCheck (CheckedContract)

namespace Inv43StoreLoad

private theorem pureBind {α β : Type} (x : α) (next : α → SolI β) :
    pure x >>= next = next x := rfl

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

private theorem mapExecutes {α β : Type} {tree : SolI α} {trace : Interaction.Transcript}
    {outcome : Except SolidityFailure α} (run : tree.Executes trace outcome) (f : α → β) :
    (f <$> tree).Executes trace (outcome.map f) := by
  induction run with
  | done result => cases result <;> exact .done _
  | request answer _ ih => exact .request answer ih

def frame (payload : List UInt8) : Frame :=
  [("creationCode", bytesValue payload), ("firstChunk", .word 0), ("secondChunk", .word 0)]

def storeEntry (c : Context) (state : SolidCore.Solidity.Source.State) (payload : List UInt8) : Runtime :=
  { state :=
      { state with
        selfBalance := SolidCore.Solidity.Shared.addWord
          (SolidCore.Solidity.Shared.Account.balanceAt c.accountBalances c.self) c.value
        worldMutatedSinceAdoption := true }
    locals := [frame payload] }

def localized (c : Context) (state : SolidCore.Solidity.Source.State) (payload : List UInt8) : Runtime :=
  let (r, ref) := (storeEntry c state payload).pushScope.allocMemory (bytesValue payload)
  { r with locals := [[], [("creationCode", ref), ("firstChunk", .word 0), ("secondChunk", .word 0)]] }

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

private theorem callReturns (state : SolidCore.Solidity.Source.State)
    (r : Runtime) (half a b : Word) :
    store.callBodyResult state (.normal (withOutputs r 0 1 2 half a b).popScope.popScope) =
      .returned {r.state with constructorOutput? := none, rawReturnData? := none} [.word a, .word b] := by
  have named := returnsAfterScopes r 0 1 2 half a b
  change collectReturnBindings outputs (withOutputs r 0 1 2 half a b).popScope.popScope =
    .ok [.word a, .word b] at named
  unfold FunctionDef.callBodyResult FunctionDef.collectReturns
  change (match collectReturnBindings outputs _ with
    | .ok values => CallResult.returned _ (values.map Value.untagFixedBytes)
    | .error err => CallResult.reverted _ err.untagFixedBytes) = _
  rw [named]
  simp only [List.map_cons, List.map_nil, Value.untagFixedBytes]
  rfl

def mergedConstructorRuns (base : Context) (sender : Word)
    (state : SolidCore.Solidity.Source.State) (payload : List UInt8) : Prop :=
  (carrierContract?.bind fun contract =>
    contract.constructWithContextTree 3 base state sender 0 [bytesValue payload]) =
      some (pure (CallResult.returned
        { (entryRuntime base sender state payload).state with
          constructorOutput? := some (0 :: payload.map UInt8.toNat), rawReturnData? := none } []))

private theorem runMergedConstructor (base : Context) (sender : Word)
    (state : SolidCore.Solidity.Source.State) (payload : List UInt8) :
    mergedConstructorRuns base sender state payload := by
  have h := selectedCarrier
  unfold mergedConstructorRuns
  cases hc : carrierContract? with
  | none => simp [hc] at h
  | some contract =>
    rw [hc] at h
    exact checkedCallOf contract h base sender state payload

/-- The selected checked store runs from its entry argument. An environment
supplies canonical CREATE replies for the actual reached world and its successor. -/
theorem checkedStoreToLoad (f : Nat) (c carrierContext : Context)
    (state leftState rightState : SolidCore.Solidity.Source.State)
    (payload : List UInt8) (base : SharedState .EVM) (ptr : UInt256) (before : List UInt8)
    (zeroValue : c.value = 0)
    (nonempty : 0 < payload.length) (bounded : payload.length ≤ 49150)
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → payload.length - payload.length / 2 ≤ limit)
    (enough : sufficientFuel payload.length ≤ f + 2)
    (room : ptr.toNat + 32 + payload.length < UInt256.size)
    (allocated : before.length = ptr.toNat + 32) :
    let half := payload.length / 2
    let left := payload.take half
    let right := payload.drop half
    let sender := c.self
    ∃ contract : CheckedContract, ∃ cut : Runtime, ∃ tree : SolI CallResult,
      storeContract? = some contract ∧
      contract.coreFunction? storeName = some store ∧
      Stmt.evalList (f+1) contract.core.table c (localized c state payload).pushScope storePrefix =
        pure (.normal cut) ∧
      cut.locals = reachedLocals 0 1 2 half 0 0 ∧
      cut.loadMemory? 1 = some (bytesValue left) ∧
      cut.loadMemory? 2 = some (bytesValue right) ∧
      contract.callFunctionWithContextTree (f+3) storeName c state [bytesValue payload] = some tree ∧
      mergedConstructorRuns carrierContext sender leftState left ∧
      mergedConstructorRuns carrierContext sender rightState right ∧
      ∀ first second : CreateResponse,
        CanonicalReply (snapshotWorld c cut.state)
          (chunkRequest c ((encodedPayload left).map normByte)) (0 :: left).toByteArray first →
        CanonicalReply first.postWorld
          (chunkRequest c ((encodedPayload right).map normByte)) (0 :: right).toByteArray second →
        ∃ final : SolidCore.Solidity.Source.State,
          tree.Executes (exchanges c cut left right first second)
            (.ok (.returned final [.word (u256ToWord first.address), .word (u256ToWord second.address)])) ∧
          snapshotWorld c final = second.postWorld ∧ first.address ≠ second.address ∧
          CarrierLoad8614.load (OpenWorld.installEVMShared base (snapshotWorld c final))
            (wordToU256 (u256ToWord first.address)) (wordToU256 (u256ToWord second.address))
            ptr before = some payload := by
  dsimp only
  have sel := selectedStore
  unfold selectedStore? at sel
  cases hc : storeContract? with
  | none => simp [hc] at sel
  | some contract =>
    rw [hc] at sel
    change contract.coreFunction? storeName = some store at sel
    let t := contract.core.table
    let r := (localized c state payload).pushScope
    let bs := payload.map UInt8.toNat
    have length : bs.length = payload.length := List.length_map _
    have byteRange : ∀ b ∈ bs, b < 256 := by
      intro b hb
      obtain ⟨byte, _, rfl⟩ := List.mem_map.mp hb
      exact byte.toFin.isLt
    obtain ⟨cut, run, locals, leftMem, rightMem, _⟩ :=
      prefixWithFrame (f+1) t c r 0 bs (by simpa only [length] using nonempty)
        (by simpa only [length] using bounded) byteRange (by change 0 < 1; decide)
        (by rfl) (Inv43Copy.loadOverwritten (storeEntry c state payload).pushScope 0 bs) (by simpa only [length] using allowed)
        (by simpa only [length, Nat.add_assoc] using enough)
    have exactFrame : cut.locals = reachedLocals 0 1 2 (payload.length / 2) 0 0 := by
      rw [locals, length]
      rfl
    -- The localized runtime allocates from memory slot 1.
    have nextMemory : r.nextMemory = 1 := rfl
    have leftReached : cut.loadMemory? 1 = some (bytesValue (payload.take (payload.length / 2))) := by
      simpa only [length, bytesValue, bs, List.map_take, nextMemory] using leftMem
    have rightReached : cut.loadMemory? 2 = some (bytesValue (payload.drop (payload.length / 2))) := by
      simpa only [length, bytesValue, bs, List.map_drop, nextMemory] using rightMem
    let suffixTree := Stmt.evalList (f+1) t c cut suffix
    let tree := store.callBodyResult state <$>
      ((fun res => res.mapRuntime (fun q => q.popScope.popScope)) <$> suffixTree)
    refine ⟨contract, cut, tree, rfl, sel, run, exactFrame, leftReached, rightReached, ?_,
      runMergedConstructor _ _ _ _, runMergedConstructor _ _ _ _, ?_⟩
    · rw [CheckedContract.callFunctionWithContextTree, sel]
      change store.call (f+3) t c state [bytesValue payload] = some tree
      unfold FunctionDef.call FunctionDef.evalBodyEntry
      have accepts : store.acceptsValue c.value = true := by rw [zeroValue]; rfl
      have binds : store.initialFrame? [bytesValue payload] = some (frame payload) := by
        simp [store, FunctionDef.initialFrame?, FunctionDef.returnDefaultBindings,
          BindingDecl.bindArgs?, BindingDecl.bindArg?, BindingDecl.defaultBinding,
          outputs, Ty.coerceValue?, Ty.defaultValue, frame, bytesValue]
      simp only [accepts, ite_true, binds]
      change some (store.callBodyResult state <$> Stmt.eval (f+3) t c (storeEntry c state payload) body) = _
      rw [bodySplice f t c state payload cut run]
    · intro first second firstReply secondReply
      let left := payload.take (payload.length / 2)
      let right := payload.drop (payload.length / 2)
      let tCarrier := (carrierContract?.map (·.core.table)).getD []
      let li := chunkInput carrierContext c.self tCarrier leftState left
      let ri := chunkInput carrierContext c.self tCarrier rightState right
      have leftInstall : CanonicalReply (snapshotWorld c cut.state)
          (chunkRequest c (li.encoded.map normByte)) (collectedCode li) first := by
        rw [collectedCode_eq, carrierCode_eq]
        exact firstReply
      have rightInstall : CanonicalReply first.postWorld
          (chunkRequest c (ri.encoded.map normByte)) (collectedCode ri) second := by
        rw [collectedCode_eq, carrierCode_eq]
        exact secondReply
      obtain ⟨nonzero₁, nonzero₂, _, _⟩ :=
        twoInstalledImages _ c _ _ _ _ first second firstReply secondReply base
      obtain ⟨distinct, read⟩ := installedRead f c cut payload li ri first second base
        leftInstall rightInstall ptr before bounded room allocated
      have suffixRun := suffixExecutes f t c cut 0 1 2 (payload.length / 2) 0 0 left right
        first second exactFrame leftReached rightReached nonzero₁ nonzero₂
      let post := afterBoth c cut left right first second
      let final := {post.state with constructorOutput? := none, rawReturnData? := none}
      have world : snapshotWorld c final = second.postWorld := rfl
      refine ⟨final, ?_, world, distinct, ?_⟩
      · have scopes := mapExecutes suffixRun (fun res => res.mapRuntime (fun q => q.popScope.popScope))
        have returns := mapExecutes scopes (store.callBodyResult state)
        change tree.Executes _ (.ok (store.callBodyResult state (.normal
          (withOutputs post 0 1 2 (payload.length / 2) (u256ToWord first.address)
            (u256ToWord second.address)).popScope.popScope))) at returns
        rw [callReturns] at returns
        exact returns
      · rw [world]
        exact read

end Inv43StoreLoad
