import OpeningLayout
import QuoteWrapperCut

set_option autoImplicit false
set_option maxHeartbeats 6000000

namespace Inv54.OpeningWrites

open Inv51.Storage Inv18.PublicHistory Inv18.PublicView Inv54.BidPrefix
open Inv54.QuoteCut (StartArgs startChecks fullOwner)
open Inv54.QuoteRead (mappingBase)

abbrev Address := BitVec 160
abbrev Store := Word × Word

/-- Neither constructor assignment occupies an engine storage slot. -/
def constructed : Memory := fun _ => 0

def applyStore (memory : Memory) (store : Store) : Memory :=
  writeField memory store.1 ⟨0, 0, 256⟩ store.2

def replay (before : Memory) (writes : List Store) : Memory :=
  writes.foldl applyStore before

theorem replay_frame (before : Memory) (writes : List Store) (cell : Word)
    (apart : cell ∉ writes.map Prod.fst) : replay before writes cell = before cell := by
  induction writes generalizing before with
  | nil => rfl
  | cons head tail ih =>
    simp only [List.map_cons, List.mem_cons, not_or] at apart
    change replay (applyStore before head) tail cell = before cell
    rw [ih _ apart.2]
    exact writeField_elsewhere _ _ _ _ _ apart.1

def maximum (args : StartArgs) : Word := args.inventory - args.inventory % args.grid

/-- Ordered source-level word stores. Slots come from the compiled engine layout. -/
def startWrites (args : StartArgs) : List Store :=
  layout.slots.zip [args.deadline, args.lot, args.target, args.inventory, maximum args, args.grid]

def engineAccepts (controller caller : Address) (args : StartArgs) : Prop :=
  caller = controller ∧ 0 < args.lot.toNat ∧
  args.target.toNat ≤ (2^128 - 1) / args.lot.toNat ∧
  args.inventory.toNat ≤ layout.inventoryLimit ∧ args.grid.toNat ≠ 0

instance (controller caller : Address) (args : StartArgs) : Decidable (engineAccepts controller caller args) :=
  inferInstanceAs (Decidable (_ ∧ _ ∧ _ ∧ _ ∧ _))

structure StartReturn where
  writes : List Store
  data : List Nat
  deriving DecidableEq

def start (controller caller : Address) (args : StartArgs) : Option StartReturn :=
  if engineAccepts controller caller args then some ⟨startWrites args, []⟩ else none

/-- Observations belong to one controller frame and its nested engine frame.
    The controller operand read is taken after the resizing loop. -/
structure Observation where
  auction : AuctionBinding
  engineController : Address
  receiver : Address
  caller : Address
  time : Word
  operandReads : StartArgs
  calldataArgs : StartArgs
  returned : StartReturn
  controllerReturn : List Nat
  floor : Word
  before : Memory
  after : Memory

def controllerAccepts (obs : Observation) : Prop :=
  obs.time.toNat < obs.operandReads.deadline.toNat ∧
  layout.openingDelay ≤ obs.operandReads.deadline.toNat - obs.time.toNat

/-- The authentication predicate attests deployment, the fresh engine prestate,
    execution of the controller path through its external dependencies, and
    commitment of both frames. The remaining fields check the projection. -/
structure Represented (authenticate : Observation → Prop) (obs : Observation) : Prop where
  authenticated : authenticate obs
  installedController : obs.engineController = obs.auction.controller
  nestedReceiver : obs.receiver = obs.auction.engine
  nestedCaller : obs.caller = obs.auction.controller
  operands : obs.calldataArgs = obs.operandReads
  floorRead : obs.floor = obs.auction.minimumCollateralAttoRepPerLot
  timed : controllerAccepts obs
  initialized : obs.before = constructed
  success : start obs.engineController obs.caller obs.calldataArgs = some obs.returned
  committedWrites : obs.after = replay obs.before obs.returned.writes
  voidReturn : obs.controllerReturn = []

theorem Represented.start_result {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) :
    engineAccepts obs.engineController obs.caller obs.operandReads ∧
    obs.returned = ⟨startWrites obs.operandReads, []⟩ := by
  have success := h.success
  rw [h.operands, start] at success
  split at success
  · rename_i guards
    exact ⟨guards, (Option.some.inj success).symm⟩
  · cases success

theorem Represented.memory {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) :
    obs.after = replay constructed (startWrites obs.operandReads) := by
  rw [h.committedWrites, h.initialized, h.start_result.2]

def ownerCell (base : MappingBase) (key : Word) : Word :=
  base key (BitVec.ofNat 256 bidsSlot)

/-- Only the mapping cells read by genesis need to avoid the six scalar stores. -/
structure MappingFrame (base : MappingBase) (key : Word) : Prop where
  nodeLinks : nodeCell base 0 0 ∉ layout.slots
  nodeLots : nodeCell base 0 1 ∉ layout.slots
  zeroBid : ownerCell base 0 ∉ layout.slots
  selectedBid : ownerCell base key ∉ layout.slots

theorem Represented.frame {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) (cell : Word) (apart : cell ∉ layout.slots) :
    obs.after cell = constructed cell := by
  rw [h.memory]
  apply replay_frame
  simpa [startWrites, layout] using apart

private theorem readbacks (args : StartArgs) :
    let memory := replay constructed (startWrites args)
    readScalars memory = ⟨false, {}, args.deadline, args.target, args.grid, args.inventory, args.lot⟩ ∧
    memory 4 = maximum args ∧ rootId memory = 0 ∧ scalar memory countField = 0 := by
  intro memory
  change (⟨decide (readField ⟨9, 0, 8⟩ (memory 9) ≠ 0),
    ⟨(memory 10).toNat, (memory 11).toNat, (memory 12).toNat, (memory 13).toNat,
      decide (readField ⟨14, 0, 8⟩ (memory 14) ≠ 0)⟩,
    memory 0, memory 2, memory 5, memory 3, memory 1⟩ : Scalars) = _ ∧ _ ∧ _ ∧ _
  simp [memory, startWrites, layout, replay, applyStore, writeField, replaceField, fieldMask,
    constructed, rootId, rootField, scalar, countField, readField]

theorem Represented.genesis {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) {key : Word} (apart : MappingFrame mappingBase key) :
    Snapshot (obs.operandReads.terms obs.auction) mappingBase obs.after Inv54.genesis ∧
    fullOwner mappingBase obs.after key = 0 ∧
    leftId mappingBase obs.after 0 = 0 ∧ rightId mappingBase obs.after 0 = 0 ∧
    obs.after 4 = maximum obs.operandReads := by
  obtain ⟨reads, maxRead, root, count⟩ := readbacks obs.operandReads
  rw [← h.memory] at reads maxRead root count
  have nodeLots := h.frame _ apart.nodeLots
  have nodeLinks := h.frame _ apart.nodeLinks
  have empty (k : Word) (sep : ownerCell mappingBase k ∉ layout.slots) :
      fullOwner mappingBase obs.after k = 0 := by
    change readField ownerField (obs.after (ownerCell mappingBase k)) = 0
    rw [h.frame _ sep]
    rfl
  refine ⟨⟨?_, count, ?_, ?_, ?_⟩, empty key apart.selectedBid, ?_, ?_, maxRead⟩
  · change rootId obs.after = 0 ∧ rawLots mappingBase obs.after (rootId obs.after) = 0
    rw [root]
    refine ⟨rfl, ?_⟩
    change (readField nodeSubtreeLots (obs.after (nodeCell mappingBase 0 1))).toNat = 0
    rw [nodeLots]
    rfl
  · constructor <;> rw [reads] <;> rfl
  · rw [reads]
  · exact (QuoteCut.fullOwner_key _ _ 0).symm.trans (empty 0 apart.zeroBid)
  · change readField nodeLeft (obs.after (nodeCell mappingBase 0 0)) = 0
    rw [nodeLinks]
    rfl
  · change readField nodeRight (obs.after (nodeCell mappingBase 0 0)) = 0
    rw [nodeLinks]
    rfl

/-- Retain the supplied later receipts and use the authenticated open projection
    as the opening receipt. -/
def receipts (later : QuoteCut.Receipts) (authenticate : Observation → Prop) : QuoteCut.Receipts :=
  { later with opened := fun auction time args memory =>
      ∃ obs, Represented authenticate obs ∧ obs.auction = auction ∧ obs.time = time ∧
        obs.operandReads = args ∧ obs.after = memory }

theorem Represented.opening {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) (later : QuoteCut.Receipts) {key : Word}
    (apart : MappingFrame mappingBase key) :
    QuoteCut.Opening (receipts later authenticate) obs.auction mappingBase obs.operandReads obs.after key := by
  obtain ⟨snapshot, owner, _⟩ := h.genesis apart
  obtain ⟨_, lot, bound, _, grid⟩ := h.start_result.1
  exact ⟨⟨obs.time, ⟨obs, h, rfl, rfl, rfl, rfl⟩, h.timed.1, h.timed.2, lot, bound, grid⟩, snapshot, owner⟩

def context (later : QuoteCut.Receipts) (authenticate : Observation → Prop)
    (obs : Observation) (forkTime : ForkTimeReads) (paid : CommittedRefunds) : QuoteCut.Context :=
  ⟨receipts later authenticate, obs.auction, mappingBase, obs.operandReads, forkTime, paid⟩

/-- All conclusions of the published theorem, with its opening supplied by the
    very observation whose committed memory starts the segment. -/
theorem abi_return_from_open {authenticate : Observation → Prop} {obs : Observation}
    (h : Represented authenticate obs) (later : QuoteCut.Receipts)
    (forkTime : ForkTimeReads) (paid : CommittedRefunds)
    {key : Word} (apart : MappingFrame mappingBase key)
    {atQuote last : QuoteCut.Cut} {state : SolidCore.Solidity.Source.State}
    (storage : atQuote.memory = QuoteRead.stateMemory state)
    (prior : QuoteCut.Segment (context later authenticate obs forkTime paid) key
      (QuoteCut.genesisCut obs.after) atQuote)
    (read : later.readQuote obs.auction atQuote.occurrence atQuote.memory key)
    (suffix : QuoteCut.Segment (context later authenticate obs forkTime paid) key atQuote last)
    (existing : fullOwner mappingBase atQuote.memory key ≠ 0)
    (unsettled : readField settledField (atQuote.memory (ownerCell mappingBase key)) = 0)
    (fuel : Nat) (enough : 131 ≤ fuel) :
    ∃ id amount preview lots ahead,
      key = QuoteCut.fullId id ∧
      QuoteCut.ReturnedBefore (context later authenticate obs forkTime paid) atQuote.occurrence key ∧
      QuoteRead.observed (fuel + 23) state key.toNat = some (SolidCore.Solidity.Source.ABI.encodeWord amount) ∧
      previewFinalization mappingBase atQuote.memory obs.operandReads.target 0 138 = some preview ∧
      Inv54.CommittedHistory.fillAt mappingBase atQuote.memory id preview = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      run mappingBase last.memory id 137 (rootId last.memory) 0 = some ahead ∧
      (∀ cap floor : Nat, cap ≤ obs.operandReads.target.toNat → lots = 0 →
        min (ahead + bidWeight mappingBase last.memory id)
          (Inv54.closeCount last.book.root cap obs.operandReads.inventory.toNat floor) -
        min ahead (Inv54.closeCount last.book.root cap obs.operandReads.inventory.toNat floor) = 0) ∧
      (∀ cap floor : Word, cap.toNat ≤ obs.operandReads.target.toNat →
        floor.toNat % obs.operandReads.grid.toNat = 0 → lots = 0 →
        ∃ result, previewFinalization mappingBase last.memory cap floor 138 = some result ∧
          Inv54.CommittedHistory.fillAt mappingBase last.memory id result = some 0) := by
  have opened := h.opening later apart
  have published := QuoteWrapper.abi_return_at_cut
    (ctx := context later authenticate obs forkTime paid) rfl storage opened prior read suffix existing unsettled fuel enough
  have cap := (prior.origin opened).1.history.1.termsMatch.cap
  have capWord : (readScalars atQuote.memory).targetLots = obs.operandReads.target :=
    BitVec.toNat_inj.mp cap
  rw [capWord] at published
  exact published

end Inv54.OpeningWrites

#print axioms Inv54.OpeningWrites.Represented.frame
#print axioms Inv54.OpeningWrites.Represented.genesis
#print axioms Inv54.OpeningWrites.Represented.opening
#print axioms Inv54.OpeningWrites.abi_return_from_open
