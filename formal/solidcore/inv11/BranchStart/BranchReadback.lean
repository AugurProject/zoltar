import CommittedAllocation
import BranchLayout

namespace Inv11.BranchStart

set_option autoImplicit false
set_option maxRecDepth 8192

open ChildSlots (Request nativeKey write)
open JournalKeys (Occurrence events)
open Inv12.CommittedAllocation
open SolidCore.Solidity.Source (keccakWord wordToBytesBE)

abbrev Storage := Nat → Nat
abbrev Store := Nat × Nat

def slot (key base offset : Nat) : Nat :=
  (keccakWord (wordToBytesBE 32 key ++ wordToBytesBE 32 base) + offset) % 2^256

def chosenSlot (r : Request) := slot (nativeKey r) branchBase chosenOffset
def cashSlot (r : Request) := slot (nativeKey r) branchBase parentCashOffset
def frozenCashSlot (r : Request) := slot r.source forkBase cashOffset
def frozenKSlot (r : Request) := slot r.source forkBase commitmentOffset
def frozenFlagSlot (r : Request) := slot r.source forkBase frozenOffset
def branchParentSlot (r : Request) := slot (nativeKey r) branchBase parentOffset
def branchFlagsSlot (r : Request) := slot (nativeKey r) branchBase startedOffset

def byte (word offset : Nat) : Nat := word / 256^offset % 256

def setByte (word offset value : Nat) : Nat :=
  let scale := 256^offset
  word % scale + value * scale + word / (scale * 256) * (scale * 256)

def stores (s : Storage) (effects : List Store) : Storage :=
  effects.foldl (fun w (key, value) => write w key value) s

@[simp] theorem stores_cons (s : Storage) (effect : Store) (rest : List Store) :
    stores s (effect :: rest) = stores (write s effect.1 effect.2) rest := rfl

@[simp] theorem stores_nil (s : Storage) : stores s [] = s := rfl

def trackedSlots (r : Request) : List Nat :=
  [chosenSlot r, cashSlot r, frozenCashSlot r, frozenKSlot r]

def Frames (effects : List Store) (keys : List Nat) : Prop :=
  ∀ effect ∈ effects, effect.1 ∉ keys

theorem framed {effects : List Store} {keys : List Nat}
    (frame : Frames effects keys) (s : Storage) {key : Nat} (member : key ∈ keys) :
    stores s effects key = s key := by
  induction effects generalizing s with
  | nil => rfl
  | cons effect rest ih =>
    rw [show stores s (effect :: rest) = stores (write s effect.1 effect.2) rest from rfl,
      ih (fun e h => frame e (List.mem_cons_of_mem _ h))]
    have different : key ≠ effect.1 := fun eq => frame effect (by simp) (eq ▸ member)
    simp [write, different]

def firstFreeze (r : Request) (cash k : Nat) (s : Storage) : Storage :=
  stores s [(frozenCashSlot r, cash), (frozenKSlot r, k),
    (frozenFlagSlot r, setByte (s (frozenFlagSlot r)) frozenByte 1)]

def updateChoice (r : Request) (exported : Nat) (s : Storage) : Storage :=
  let chosen := s (chosenSlot r) + exported
  stores s [(chosenSlot r, chosen),
    (cashSlot r, s (frozenCashSlot r) * chosen / s (frozenKSlot r))]

def hits (r : Request) : Occurrence → Prop
  | .slot (.choose source choice) => nativeKey (⟨source, choice.outcome⟩ : Request) = nativeKey r
  | _ => False

-- Effects are in commit order. A hit includes the two source writes in order.
-- The accompanying effects cover all other SSTOREs projected to this account.
inductive PackedRun (r : Request) : Storage → List Occurrence → Storage → Prop
  | done (s) : PackedRun r s [] s
  | skip {s last rest effects occ} (miss : ¬ hits r occ)
      (frame : Frames effects (trackedSlots r))
      (tail : PackedRun r (stores s effects) rest last) :
      PackedRun r s (occ :: rest) last
  | choose {s last rest before after source choice}
      (hit : hits r (.slot (.choose source choice)))
      (prefixFrame : Frames before (trackedSlots r))
      (suffixFrame : Frames after (trackedSlots r))
      (tail : PackedRun r
        (stores (updateChoice r choice.commitment (stores s before)) after) rest last) :
      PackedRun r s (.slot (.choose source choice) :: rest) last

def Matching (r : Request) (rows : List Occurrence) : Prop :=
  ∀ source choice, Occurrence.slot (.choose source choice) ∈ rows →
    hits r (.slot (.choose source choice)) → source = r.source

def Fold (seals : Nat → GrossShare.Seal) (s : ChildSlots.Storage) (rows : List Occurrence) :=
  (events rows).foldl (ChildSlots.step nativeKey seals) s

def Aligned (r : Request) (seals : Nat → GrossShare.Seal) (s : Storage)
    (model : ChildSlots.Storage) : Prop :=
  s (chosenSlot r) = (model.counters (nativeKey r)).commitment ∧
  s (cashSlot r) = (model.counters (nativeKey r)).gross ∧
  s (frozenCashSlot r) = (GrossShare.snapshot (seals r.source)).cash ∧
  s (frozenKSlot r) = (GrossShare.snapshot (seals r.source)).commitment

private theorem frameAligned {r : Request} {seals : Nat → GrossShare.Seal}
    {s : Storage} {model : ChildSlots.Storage} {effects : List Store}
    (frame : Frames effects (trackedSlots r)) (h : Aligned r seals s model) :
    Aligned r seals (stores s effects) model := by
  obtain ⟨k, cash, frozenCash, frozenK⟩ := h
  exact ⟨(framed frame s (by simp [trackedSlots])).trans k,
    (framed frame s (by simp [trackedSlots])).trans cash,
    (framed frame s (by simp [trackedSlots])).trans frozenCash,
    (framed frame s (by simp [trackedSlots])).trans frozenK⟩

def distinct (r : Request) : Prop := (trackedSlots r).Nodup

theorem packedRefines {r : Request} {s last : Storage} {rows : List Occurrence}
    (run : PackedRun r s rows last) (separate : distinct r)
    {seals : Nat → GrossShare.Seal} {model : ChildSlots.Storage}
    (start : Aligned r seals s model) (matching : Matching r rows) :
    Aligned r seals last (Fold seals model rows) := by
  induction run generalizing model with
  | done => exact start
  | @skip s last rest effects occ miss frame _ ih =>
    have next := frameAligned frame start
    have tail : Matching r rest := fun source choice mem => matching source choice (List.mem_cons_of_mem _ mem)
    cases occ with
    | query => exact ih next tail
    | slot e =>
      cases e with
      | other => exact ih next tail
      | prepare request =>
        exact ih (by simpa [Aligned, ChildSlots.step, (ChildSlots.prepare_counters ..).1] using next) tail
      | choose source choice =>
        have different : nativeKey r ≠ nativeKey ⟨source, choice.outcome⟩ := fun eq => miss eq.symm
        exact ih (by simpa [Aligned, ChildSlots.step, ChildSlots.allocate,
          (ChildSlots.prepare_counters ..).1, write, different] using next) tail
  | @choose s last rest before after source choice hit pre post _ ih =>
    have same := matching source choice (by simp) hit
    subst source
    have key : nativeKey (⟨r.source, choice.outcome⟩ : Request) = nativeKey r := hit
    have tail : Matching r rest := fun source choice mem => matching source choice (List.mem_cons_of_mem _ mem)
    apply ih _ tail
    apply frameAligned post
    obtain ⟨k, cash, frozenCash, frozenK⟩ := frameAligned pre start
    simp only [distinct, trackedSlots, List.nodup_cons, List.mem_cons, List.not_mem_nil,
      or_false, not_or] at separate
    obtain ⟨⟨kc, kf, kk⟩, ⟨cf, ck⟩, _, _⟩ := separate
    simp [Aligned, updateChoice, write, ChildSlots.step, ChildSlots.allocate,
      key, kc, Ne.symm kf, Ne.symm kk,
      Ne.symm cf, Ne.symm ck, k, frozenCash, frozenK, Inv12.addChoice, Inv12.grossCash]

def receipt (r : Request) (s : Storage) : Nat × Nat :=
  (nativeKey r, s (cashSlot r))

/-- The non-shortcut arm of startBranch, through its BranchStarted operand.
The first effects include the lock, frozen shortcut and preparation. The
second segment follows the packed started-bit write, through the emit cut. -/
def startBranch (r : Request) (s : Storage) (prefixEffects tailEffects : List Store)
    (time deadline : Nat) : Option (Nat × Nat) :=
  let prepared := stores s prefixEffects
  if prepared (branchParentSlot r) % 2^248 != r.source ||
      byte (prepared (branchFlagsSlot r)) preparedByte = 0 ||
      byte (prepared (frozenFlagSlot r)) frozenByte = 0 ||
      byte (prepared (branchFlagsSlot r)) startedByte != 0 || time < deadline then none
  else
    let flags := setByte (prepared (branchFlagsSlot r)) startedByte 1
    some (receipt r (stores (write prepared (branchFlagsSlot r) flags) tailEffects))

theorem startOperand {r : Request} {s : Storage} {pre tail : List Store} {time deadline : Nat}
    {result : Nat × Nat} (ran : startBranch r s pre tail time deadline = some result)
    (preFrame : Frames pre [cashSlot r]) (tailFrame : Frames tail [cashSlot r])
    (flagsSeparate : cashSlot r ≠ branchFlagsSlot r) :
    result = (nativeKey r, s (cashSlot r)) := by
  dsimp only [startBranch] at ran
  split at ran
  · contradiction
  · have eq := (Option.some.inj ran).symm
    simpa [receipt, framed tailFrame _ List.mem_cons_self, write, flagsSeparate,
      framed preFrame s List.mem_cons_self] using eq

def packedFreeze (c : Cut) (r : Request) (pre : List Store) : Storage :=
  firstFreeze r c.reads.coordinatorCash c.reads.coordinatorK (stores (fun _ => 0) pre)

private theorem sealedInputs (c : Cut) (r : Request) (source : r.source = c.source) :
    (GrossShare.snapshot (c.seals r.source)).cash = c.reads.coordinatorCash ∧
    (GrossShare.snapshot (c.seals r.source)).commitment = c.reads.coordinatorK := by
  obtain ⟨_, cash, k, _⟩ := Inv12.FreezeInventory.freeze_inventory c.roots c.cohort c.reads
  rw [source]
  simpa [Cut.seals, Cut.trace, Inv12.Journal.Trace.seals, Cut.inventory,
    Inv12.Journal.Cut.seal, GrossShare.snapshot] using And.intro cash.symm k.symm

private theorem matchingKeys {rows all : List Occurrence} {r : Request}
    (checked : JournalKeys.check nativeKey all = true) (covered : JournalKeys.scope all r)
    (subset : ∀ occ ∈ rows, occ ∈ all) : Matching r rows := by
  intro source choice mem hit
  by_contra different
  exact JournalKeys.check_separate checked ⟨source, choice.outcome⟩ r
    (List.mem_filterMap.mpr ⟨_, subset _ mem, rfl⟩) covered different hit

private theorem priorZero {scope : Inv12.PendingHistory.Scope} {c : Cut}
    {clearing : Inv12.PendingHistory.Clearing scope} {s : State scope}
    {prior all : List Occurrence} {r : Request} (cut : AtCut c clearing prior s)
    (source : r.source = c.source) (checked : JournalKeys.check nativeKey all = true)
    (covered : JournalKeys.scope all r) (subset : ∀ occ ∈ prior, occ ∈ all) :
    (ChildSlots.run nativeKey c.seals (events prior)).counters (nativeKey r) = ⟨0, 0, 0⟩ := by
  have covers : ChildSlots.Covered (JournalKeys.scope all) (events prior) := by
    intro e mem req found
    obtain ⟨occ, inPrior, eq⟩ := List.mem_filterMap.mp mem
    cases occ with
    | query => contradiction
    | slot actual =>
      cases Option.some.inj eq
      exact List.mem_filterMap.mpr ⟨_, subset _ inPrior, found⟩
  have noChoices : (events prior).filterMap (ChildSlots.project r.source) = [] := by
    apply List.eq_nil_iff_forall_not_mem.mpr
    intro owner mem
    obtain ⟨event, present, proj⟩ := List.mem_filterMap.mp mem
    cases event with
    | other => contradiction
    | prepare => contradiction
    | choose parent choice =>
      have ne := cut.noSourceRequest _ present ⟨parent, choice.outcome⟩ rfl
      simp [ChildSlots.project, source, ne] at proj
  simpa [noChoices, GrossShare.state, Inv12.Choices.run, Inv12.Choices.initial, ChildSlots.view] using
    (ChildSlots.projection (JournalKeys.check_separate checked) c.seals covers r covered).1

structure StartCut {scope : Inv12.PendingHistory.Scope} (c : Cut)
    (clearing : Inv12.PendingHistory.Clearing scope) (prior : List Occurrence)
    (entries : List Inv12.Journal.Entry) (s last : State scope) (r : Request)
    (read : Nat × Nat) : Prop where
  cut : AtCut c clearing prior s
  stream : Stream c clearing s entries last
  source : r.source = c.source
  keyCheck : JournalKeys.check nativeKey ((prior ++ slots c entries) ++ [.query ⟨r, read.2⟩]) = true
  packed : ∃ pre raw startPre startTail time,
    distinct r ∧ frozenFlagSlot r ∉ trackedSlots r ∧
    Frames pre (frozenFlagSlot r :: trackedSlots r) ∧
    PackedRun r (packedFreeze c r pre) (slots c entries) raw ∧
    Frames startPre [cashSlot r] ∧ Frames startTail [cashSlot r] ∧
    cashSlot r ≠ branchFlagsSlot r ∧
    (c.time :: entries.map Inv12.Journal.Entry.time ++ [time]).Pairwise (· ≤ ·) ∧
    startBranch r raw startPre startTail time (Inv12.SourceGuard.deadline c.forkTime) = some read

def exports (rows : List Occurrence) (source : Nat) : List Inv11.Choice :=
  (ChoiceWrites.ownersAt rows source).map fun choice =>
    ⟨choice.owner, nativeKey ⟨source, choice.outcome⟩, choice.commitment⟩

private theorem freezeWords (seed : Storage) (chosen gross cash k flags cashValue kValue bit : Nat)
    (apart : [flags, chosen, gross, cash, k].Nodup) :
    let after := stores seed [(cash, cashValue), (k, kValue), (flags, setByte (seed flags) bit 1)]
    after chosen = seed chosen ∧ after gross = seed gross ∧ after cash = cashValue ∧
      after k = kValue := by
  simp only [List.nodup_cons, List.mem_cons, List.not_mem_nil, or_false, not_or] at apart
  obtain ⟨⟨ac, ag, af, ak⟩, ⟨_, cf, ck⟩, ⟨gf, gk⟩, fk, _⟩ := apart
  simp [write, Ne.symm ac, Ne.symm ag, Ne.symm af, Ne.symm ak, cf, ck, gf, gk, fk]

private theorem freezeAligned (c : Cut) (r : Request) (pre : List Store)
    (model : ChildSlots.Storage) (sep : distinct r) (flag : frozenFlagSlot r ∉ trackedSlots r)
    (genesisFrame : Frames pre (frozenFlagSlot r :: trackedSlots r))
    (zero : model.counters (nativeKey r) = ⟨0, 0, 0⟩)
    (inputs : (GrossShare.snapshot (c.seals r.source)).cash = c.reads.coordinatorCash ∧
      (GrossShare.snapshot (c.seals r.source)).commitment = c.reads.coordinatorK) :
    Aligned r c.seals (packedFreeze c r pre) model := by
  have apart := List.nodup_cons.mpr ⟨flag, sep⟩
  have seedK := framed genesisFrame (fun _ => 0) (key := chosenSlot r) (by simp [trackedSlots])
  have seedCash := framed genesisFrame (fun _ => 0) (key := cashSlot r) (by simp [trackedSlots])
  obtain ⟨k, gross, frozenCash, frozenK⟩ := freezeWords (stores (fun _ => 0) pre)
    (chosenSlot r) (cashSlot r) (frozenCashSlot r) (frozenKSlot r) (frozenFlagSlot r)
    c.reads.coordinatorCash c.reads.coordinatorK frozenByte apart
  exact ⟨k.trans (seedK.trans (congrArg ChildSlots.Counters.commitment zero).symm),
    gross.trans (seedCash.trans (congrArg ChildSlots.Counters.gross zero).symm),
    frozenCash.trans inputs.1.symm, frozenK.trans inputs.2.symm⟩

theorem readback {scope : Inv12.PendingHistory.Scope} {c : Cut}
    {clearing : Inv12.PendingHistory.Clearing scope} {s last : State scope}
    {prior : List Occurrence} {entries : List Inv12.Journal.Entry} {r : Request} {read : Nat × Nat}
    (run : StartCut c clearing prior entries s last r read) (positive : 0 < c.reads.coordinatorK) :
    let k := (last.coordinator.counters (nativeKey r)).commitment
    read = (nativeKey r, c.reads.coordinatorCash * k / c.reads.coordinatorK) ∧
    (⟨k, read.2⟩ : Allocation) =
      Inv11.run ⟨c.reads.coordinatorCash, c.reads.coordinatorK⟩ (nativeKey r)
        (exports (prior ++ slots c entries) r.source) := by
  obtain ⟨pre, raw, startPre, startTail, time, sep, flag, genesisFrame, packed, preFrame,
    tailFrame, flagsSeparate, _, ran⟩ := run.packed
  have inputs := sealedInputs c r run.source
  have covered : JournalKeys.scope ((prior ++ slots c entries) ++ [.query ⟨r, read.2⟩]) r := by
    exact List.mem_filterMap.mpr ⟨_, List.mem_append_right _ List.mem_cons_self, rfl⟩
  have zero := priorZero run.cut run.source run.keyCheck covered
    (fun _ mem => List.mem_append_left _ (List.mem_append_left _ mem))
  have anchor := freezeAligned c r pre _ sep flag genesisFrame zero inputs
  have packedRead := (packedRefines packed sep anchor
    (matchingKeys run.keyCheck covered (fun _ mem => List.mem_append_left _ (List.mem_append_right _ mem)))).2.1
  have history := run.stream.writes run.cut.coordinatorHistory
  have counters := (ChoiceWrites.history_refines history).1
  have decoded : raw (cashSlot r) = (last.coordinator.counters (nativeKey r)).gross := by
    rw [counters]
    simpa [Fold, JournalKeys.events, List.filterMap_append, ChildSlots.run, List.foldl_append] using packedRead
  have operand := startOperand ran preFrame tailFrame flagsSeparate
  rw [decoded] at operand
  have totals := ChoiceWrites.history_totals (history.frame (.query ⟨r, read.2⟩) trivial)
    run.keyCheck r covered (inputs.2 ▸ positive)
  have noWrite (rows : List Occurrence) : ChoiceWrites.ownersAt (rows ++ [.query ⟨r, read.2⟩]) r.source =
      ChoiceWrites.ownersAt rows r.source := by
    simp [ChoiceWrites.ownersAt, JournalKeys.events, List.filterMap_append]
  dsimp only at totals
  rw [noWrite] at totals
  have snapshot : GrossShare.snapshot (c.seals r.source) =
      ⟨c.reads.coordinatorCash, c.reads.coordinatorK⟩ := by
    obtain ⟨cash, k⟩ := inputs
    cases h : GrossShare.snapshot (c.seals r.source) with
    | mk x y =>
      rw [h] at cash k
      exact congrArg₂ Snapshot.mk cash k
  dsimp only
  constructor
  · rw [operand, totals.2.2.1]
    exact congrArg (fun (snap : Snapshot) => (nativeKey r, snap.cash *
      (last.coordinator.counters (nativeKey r)).commitment / snap.commitment)) snapshot
  · rw [operand]
    exact totals.2.2.2.1.trans (congrArg (fun snap => Inv11.run snap (nativeKey r)
      (exports (prior ++ slots c entries) r.source)) snapshot)

theorem groupedReadback {scope : Inv12.PendingHistory.Scope} {c : Cut}
    {clearing : Inv12.PendingHistory.Clearing scope} {s last : State scope}
    {prior : List Occurrence} {entries : List Inv12.Journal.Entry} {r : Request} {read : Nat × Nat}
    (run : StartCut c clearing prior entries s last r read) (positive : 0 < c.reads.coordinatorK)
    (groups : List (List Inv11.Choice))
    (grouped : groups.flatten.Perm (exports (prior ++ slots c entries) r.source)) :
    let k := subtotals (nativeKey r) groups
    read = (nativeKey r, c.reads.coordinatorCash * k / c.reads.coordinatorK) := by
  obtain ⟨operand, allocation⟩ := readback run positive
  have groupedAllocation := Inv11.grouping ⟨c.reads.coordinatorCash, c.reads.coordinatorK⟩
    (nativeKey r) _ groups positive grouped
  have child : read.1 = nativeKey r := congrArg Prod.fst operand
  exact Prod.ext child (congrArg Allocation.parentCash (allocation.trans groupedAllocation))

theorem reorderedReadback {scope otherScope : Inv12.PendingHistory.Scope} {c d : Cut}
    {clearing : Inv12.PendingHistory.Clearing scope} {other : Inv12.PendingHistory.Clearing otherScope}
    {s last : State scope} {t final : State otherScope} {r : Request}
    {prior prior' : List Occurrence} {entries entries' : List Inv12.Journal.Entry}
    {read read' : Nat × Nat}
    (left : StartCut c clearing prior entries s last r read)
    (right : StartCut d other prior' entries' t final r read')
    (positive : 0 < c.reads.coordinatorK)
    (cash : c.reads.coordinatorCash = d.reads.coordinatorCash)
    (commitment : c.reads.coordinatorK = d.reads.coordinatorK)
    (permuted : (exports (prior ++ slots c entries) r.source).Perm
      (exports (prior' ++ slots d entries') r.source)) :
    read = read' := by
  obtain ⟨leftOperand, leftAllocation⟩ := readback left positive
  obtain ⟨rightOperand, rightAllocation⟩ := readback right (commitment ▸ positive)
  have reordered := Inv11.reordering ⟨c.reads.coordinatorCash, c.reads.coordinatorK⟩
    (nativeKey r) positive permuted
  rw [cash, commitment] at reordered leftAllocation
  exact Prod.ext ((congrArg Prod.fst leftOperand).trans (congrArg Prod.fst rightOperand).symm)
    (congrArg Allocation.parentCash (leftAllocation.trans (reordered.trans rightAllocation.symm)))

#print axioms framed
#print axioms packedRefines
#print axioms startOperand
#print axioms readback
#print axioms groupedReadback
#print axioms reorderedReadback

end Inv11.BranchStart
