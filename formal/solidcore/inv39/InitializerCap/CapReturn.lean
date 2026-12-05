import CapPrefix
import WordJournal

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Init.Marker Inv39.Init.Marker.ActualSuffix Inv39.CommittedWrites
namespace Inv39.InitializerCap

set_option maxHeartbeats 400000

def writtenName (number : Nat) : List Source.Byte :=
  namePrefix ++ Inv45.Decimal.decimal (Shared.norm number)

def writtenSymbol (number : Nat) : List Source.Byte :=
  [82,69,80] ++ Inv45.Decimal.decimal (Shared.norm number)

private theorem eventFrame (base : State) (c : Context) (label : String) (es : List Source.Expr)
    (valid : ∀ e ∈ es, Frame.ReadOnly e) :
    Frame.StmtPreserves (fun r => r.state.storage = base.storage) model.core.table c (.emitEvent label es) := by
  intro n r hr
  cases n with
  | zero => rw [Stmt.eval]; exact Frame.failure _
  | succ n =>
    rw [Stmt.eval]
    dsimp only
    have scheduled (ids : List Nat) : ∀ x ∈ ids.filterMap (fun i => es[i]?), Frame.ReadOnly x := by
      intro x hx
      obtain ⟨i,_,get⟩ := List.mem_filterMap.mp hx
      exact valid x (List.mem_of_getElem? get)
    apply Frame.bind (Frame.caught (Frame.inputs _ (scheduled _) _ c r))
    rintro (err|⟨vs,mid⟩) eq
    · exact Frame.pureValue (P := fun res : Result => res.runtime.state.storage = base.storage) _ hr
    · change mid = r at eq
      subst mid
      dsimp only
      split <;> first | exact Frame.pureValue (P := fun res : Result => res.runtime.state.storage = base.storage) _ hr | skip
      split
      · rename_i next ok
        exact Frame.pureValue (P := fun res : Result => res.runtime.state.storage = base.storage)
          (.normal next) ((logPreservesStorage _ _ _ _ _ ok).1.trans hr)
      · exact Frame.pureValue (P := fun res : Result => res.runtime.state.storage = base.storage) _ hr

private theorem sameSlotStorage {s t : State} (same : s.storage = t.storage) (slot word : Nat) :
    (s.storeSlot slot word).storage = (t.storeSlot slot word).storage :=
  congrArg (fun storage => StorageMap.insertLoop storage slot word) same

private theorem sameBytesStorage {s t : State} (same : s.storage = t.storage) (slot : Nat) (bytes : List Source.Byte) :
    (s.storeStorageBytesAt slot bytes).storage = (t.storeStorageBytesAt slot bytes).storage := by
  have clear (n pos : Nat) (a b : State) (eq : a.storage = b.storage) :
      (a.clearStorageBytesLongSlotsFuel n slot pos).storage =
        (b.clearStorageBytesLongSlotsFuel n slot pos).storage := by
    induction n generalizing a b pos with
    | zero => exact eq
    | succ n ih =>
      rw [State.clearStorageBytesLongSlotsFuel, State.clearStorageBytesLongSlotsFuel]
      exact ih _ _ _ (sameSlotStorage eq _ _)
  have write (n pos : Nat) (a b : State) (bs : List Source.Byte) (eq : a.storage = b.storage) :
      (a.storeStorageBytesLongSlotsFuel n slot pos bs).storage =
        (b.storeStorageBytesLongSlotsFuel n slot pos bs).storage := by
    induction n generalizing pos a b bs with
    | zero => exact eq
    | succ n ih =>
      cases bs with
      | nil => exact eq
      | cons byte tail =>
        rw [State.storeStorageBytesLongSlotsFuel, State.storeStorageBytesLongSlotsFuel] <;> try exact List.cons_ne_nil _ _
        exact ih _ _ _ _ (sameSlotStorage eq _ _)
  have load : s.loadSlot slot = t.loadSlot slot := by simp only [State.loadSlot, same]
  unfold State.storeStorageBytesAt State.clearStorageBytesLongSlots
  rw [load]
  apply clear
  split
  · exact sameSlotStorage same _ _
  · exact sameSlotStorage (write _ _ _ _ _ same) _ _

/-- The suffix consumes the actual decimal result and the cleaned public cap
local. Once the cap is stored, only the certified initialization event remain. -/
theorem suffixStorage (before : State) (sender self key cap number : Nat) (result : Result)
    (run : (Stmt.evalList 49995 model.core.table (Child.callContext sender self)
      (markedEntry (Child.callContext sender self) before key cap number) metadataTail).runWith [] = .ok result) :
    result.runtime.state.storage =
      ((metadataExit before (universeWord before key) (Shared.norm number) (writtenName number) (writtenSymbol number)).storeSlot
        theoretical.slot (Shared.norm cap)).storage := by
  let c := Child.callContext sender self
  let marked := markedEntry c before key cap number
  let frames : LocalEnv := [[], [], [], entryFrame key (Shared.norm cap) (Shared.norm number)]
  have first := advance 49995 c marked (empty marked hoist) _ _ result (emptyRun 49994 c marked hoist) run
  obtain ⟨after,out,next,id,_,_,same,nextState,nextLocals,cell,conversion⟩ :=
    conversionRun 49908 c marked frames (Shared.norm number) rfl rfl rfl
  rw [show Shared.norm (Shared.norm number) = Shared.norm number from Nat.mod_mod _ _] at cell
  have rest := advance 49995 c (empty marked hoist) next _ _ result conversion first
  have hoistRead : next.lookupLocal? hoist = some (.memoryRef id) := by
    simp [Runtime.lookupLocal?,nextLocals,LocalEnv.lookup?,Source.Frame.lookup?]
  let numbered := next.declareLocal "number" (.memoryRef id)
  have rest := advance 49995 c next numbered _ _ result (numberRun 49994 c next id hoistRead) rest
  have numRead : numbered.lookupLocal? "number" = some (.memoryRef id) := by
    simp [numbered,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.declare,nextLocals,LocalEnv.lookup?,Source.Frame.lookup?]
  let named : Runtime := {numbered with state := numbered.state.storeStorageBytesAt 3 (writtenName number)}
  have nameStep := metadataRun 49994 c numbered namePrefix _ id .name (Or.inl rfl) numRead cell rfl (by decide)
  have rest := advance 49995 c numbered named _ _ result nameStep rest
  let symbolized : Runtime := {named with state := named.state.storeStorageBytesAt 4 (writtenSymbol number)}
  have symbolStep := metadataRun 49994 c named [82,69,80] _ id .symbol (Or.inr rfl) numRead cell rfl (by decide)
  have rest := advance 49995 c named symbolized _ _ result symbolStep rest
  have capRead : symbolized.lookupLocal? "totalTheoreticalSupplyAttoRep_" = some (.word (Shared.norm cap)) := by
    simp [symbolized,named,numbered,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.declare,
      nextLocals,LocalEnv.lookup?,Source.Frame.lookup?,frames,entryFrame,hoist]
  let stored : Runtime := {symbolized with state := symbolized.state.storeSlot theoretical.slot (Shared.norm cap)}
  have capStep : Stmt.eval 49995 model.core.table c symbolized
      (.assign (.storage "totalTheoreticalSupplyAttoRep")
        (.castOp .uintCleanup 256 (.var "totalTheoreticalSupplyAttoRep_"))) = pure (.normal stored) := by
    have clean := cleanupWord c.checked (Shared.norm cap)
    rw [show Shared.norm (Shared.norm cap) = Shared.norm cap from Nat.mod_mod _ _] at clean
    have write := capWrite c symbolized (Shared.norm cap) rfl
    rw [show Shared.norm (Shared.norm cap) = Shared.norm cap from Nat.mod_mod _ _] at write
    exact scalarStoreRun _ _ _ _ _ _ _ _ (wordCast _ _ _ _ _ _ capRead clean) write
  have rest := advance 49995 c symbolized stored _ _ result capStep rest
  have events : ∀ s ∈ metadataTail.drop 6,
      Frame.StmtPreserves (fun r => r.state.storage = stored.state.storage) model.core.table c s := by
    intro s hs
    change s ∈ [_] at hs
    have eq := List.mem_singleton.mp hs
    subst s
    apply eventFrame
    intro e he
    simp only [List.mem_cons,List.not_mem_nil,or_false] at he
    rcases he with rfl|rfl|rfl|rfl|rfl
    all_goals first | exact Frame.localRead _ | exact Frame.fieldRead _ _
  have final := Frame.selected (Frame.sequence events 49995 stored rfl) [] result rest
  change result.runtime.state.storage = stored.state.storage at final
  refine final.trans ?_
  change (((next.state.storeStorageBytesAt 3 (writtenName number)).storeStorageBytesAt 4
    (writtenSymbol number)).storeSlot theoretical.slot (Shared.norm cap)).storage = _
  have scalar : next.state.storage =
      ((before.storeSlot 6 (universeWord before key)).storeSlot 7 (Shared.norm number)).storage :=
    (congrArg State.storage (nextState.trans same)).trans rfl
  exact sameSlotStorage (sameBytesStorage (sameBytesStorage scalar 3 (writtenName number))
    4 (writtenSymbol number)) theoretical.slot (Shared.norm cap)

theorem publicStorage {before post owner target key cap number}
    (keyFit : key < 2^248) (actual : InitializedReturn before post owner target key cap number) :
    post.storage =
      ((metadataExit before (universeWord before key) (Shared.norm number) (writtenName number) (writtenSymbol number)).storeSlot
        theoretical.slot (Shared.norm cap)).storage := by
  obtain ⟨out,run⟩ := actual
  obtain ⟨result, body, storage, _⟩ := publicPrefix before post owner target key cap number out keyFit run
  exact storage.trans (suffixStorage before owner target key cap number result body)

theorem publicCap {before post owner target key cap number} (keyFit : key < 2^248)
    (actual : InitializedReturn before post owner target key cap number) :
    post.loadSlot theoretical.slot = Shared.norm cap := by
  have storage := publicStorage keyFit actual
  calc
    post.loadSlot theoretical.slot =
        ((metadataExit before (universeWord before key) (Shared.norm number) (writtenName number) (writtenSymbol number)).storeSlot
          theoretical.slot (Shared.norm cap)).loadSlot theoretical.slot :=
      by rw [State.loadSlot, storage]; rfl
    _ = Shared.norm cap := loadChanged _ _ _ (Nat.mod_lt _ (by decide))

end Inv39.InitializerCap
