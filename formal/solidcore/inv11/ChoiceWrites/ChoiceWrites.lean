import ChoiceSource
import JournalKeys

namespace Inv11.ChoiceWrites

set_option autoImplicit false

open ChildSlots (Event Request nativeKey write)
open Inv12.ExportInventory (ChoiceCall)

def input {s : Inv12.ExportInventory.Storage} (call : ChoiceCall s)
    (source target : Nat) (seals : Nat → GrossShare.Seal) : Input :=
  let frozen := GrossShare.snapshot (seals source)
  ⟨source, call.outcome, call.owner, nativeKey ⟨source, call.outcome⟩,
    call.returned, target, frozen.cash, frozen.commitment⟩

def event (i : Input) : Event := .choose i.source ⟨i.owner, i.outcome, i.position.rep, i.position.commitment⟩

theorem export_link {s : Inv12.ExportInventory.Storage} (call : ChoiceCall s)
    (source target time : Nat) (seals : Nat → GrossShare.Seal) :
    event (input call source target seals) =
      (Inv12.Journal.Entry.mk time (.choose call.read)).slots source := rfl

private theorem write_twice {α : Type} (f : Nat → α) (key : Nat) (a b : α) :
    write (write f key a) key b = write f key b := by
  funext k
  by_cases same : k = key <;> simp [write, same]

private theorem read_write {α : Type} (f : Nat → α) (key : Nat) (a : α) :
    write f key a key = a := by simp [write]

private def written (s : Storage) (i : Input) (backing chosen gross assigned : Nat) : Storage :=
  { s.record i with
    counters := write s.counters i.child ⟨backing, chosen, gross⟩
    assignedCash := write s.assignedCash i.source assigned }

private theorem normalized (s : Storage) (i : Input) (accept : Import) :
    execute i accept s = (do
      let prior := s.counters i.child
      guard (i.position.rep ≠ 0)
      let backing ← checked (prior.backing + i.position.rep)
      let chosen ← checked (prior.commitment + i.position.commitment)
      guard (i.forkCommitment ≠ 0)
      let gross ← mulDiv i.forkCash chosen i.forkCommitment
      let delta ← sub gross prior.gross
      let assigned ← checked (s.assignedCash i.source + delta)
      let next := written s i backing chosen gross assigned
      guard (accept next ⟨i.child, i.owner, i.position, i.target⟩ = true)
      pure next) := by
  simp only [execute, Storage.setBacking, Storage.setCommitment, Storage.setParentCash,
    Storage.setAssignedCash, read_write, write_twice]
  rfl

private theorem guard_ok {p : Prop} [Decidable p] {x : Unit} (h : guard p = some x) : p := by
  by_contra no
  simp [guard, no] at h

private theorem checked_value {n v : Nat} (h : checked n = some v) : n = v := by
  unfold checked at h
  split at h <;> simp_all

private theorem sub_value {a b v : Nat} (h : sub a b = some v) : b ≤ a ∧ a - b = v := by
  unfold sub at h
  split at h <;> simp_all

theorem success {i : Input} {s after : Storage} {accept : Import}
    (ran : execute i accept s = some after) :
    let prior := s.counters i.child
    let k := prior.commitment + i.position.commitment
    let gross := i.forkCash * k / i.forkCommitment
    let next : Storage := { s.record i with
      counters := write s.counters i.child ⟨prior.backing + i.position.rep, k, gross⟩
      assignedCash := write s.assignedCash i.source (s.assignedCash i.source + (gross - prior.gross)) }
    after = next ∧ 0 < i.forkCommitment ∧ prior.gross ≤ gross ∧
      accept next ⟨i.child, i.owner, i.position, i.target⟩ = true := by
  rw [normalized] at ran
  obtain ⟨_, _, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨backing, bh, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨chosen, kh, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨_, nonzero, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨gross, gh, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨delta, dh, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨assigned, ah, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨_, imported, result⟩ := Option.bind_eq_some_iff.mp ran
  have nz := guard_ok nonzero
  have quotient : checked (i.forkCash * chosen / i.forkCommitment) = some gross := by
    simpa [mulDiv, nz] using gh
  have cash := sub_value dh
  have backingEq := checked_value bh
  have chosenEq := checked_value kh
  have grossEq := checked_value quotient
  have deltaEq := cash.2
  have assignedEq := checked_value ah
  subst backing chosen gross delta assigned
  exact ⟨(Option.some.inj result).symm, Nat.pos_of_ne_zero nz, cash.1, guard_ok imported⟩

def project (s : Storage) (model : ChildSlots.Storage) : Prop :=
  s.counters = model.counters ∧ s.assignedCash = model.assigned

theorem step_refines {ledger : Inv12.ExportInventory.Storage} (call : ChoiceCall ledger)
    (source target : Nat) (seals : Nat → GrossShare.Seal)
    {s after : Storage} {model : ChildSlots.Storage} {accept : Import}
    (before : project s model) (ran : execute (input call source target seals) accept s = some after) :
    project after (ChildSlots.step nativeKey seals model (event (input call source target seals))) := by
  obtain ⟨rfl, _, _, _⟩ := success ran
  obtain ⟨counters, assigned⟩ := before
  simp [project, event, input, ChildSlots.step, ChildSlots.allocate,
    ChildSlots.prepare_counters, Inv12.addChoice, Inv12.grossCash, Inv12.assignDelta, counters, assigned]

/-- Observable coordinator cuts. Prefix calls and other transactions frame these
slots between steps. Export evidence and import success are supplied per call. -/
inductive History (seals : Nat → GrossShare.Seal) : List JournalKeys.Occurrence → Storage → Prop
  | start : History seals [] initial
  | frame {prior s} (h : History seals prior s) (occ : JournalKeys.Occurrence)
      (frames : match occ with | .slot (.choose ..) => False | _ => True) :
      History seals (prior ++ [occ]) s
  | commit {prior s after ledger} (h : History seals prior s) (call : ChoiceCall ledger)
      (source target : Nat) (accept : Import)
      (fresh : (s.choice source call.owner).recorded = false)
      (ran : execute (input call source target seals) accept s = some after) :
      History seals (prior ++ [.slot (event (input call source target seals))]) after

theorem history_refines {seals : Nat → GrossShare.Seal} {rows : List JournalKeys.Occurrence}
    {s : Storage} (history : History seals rows s) :
    project s (ChildSlots.run nativeKey seals (JournalKeys.events rows)) := by
  induction history with
  | start => exact ⟨rfl, rfl⟩
  | frame _ occ frames ih =>
    cases occ with
    | query => simpa [JournalKeys.events, List.filterMap_append] using ih
    | slot e =>
      cases e with
      | choose => exact False.elim frames
      | other => simpa [project, JournalKeys.events, ChildSlots.run, List.filterMap_append,
          List.foldl_append, ChildSlots.step] using ih
      | prepare => simpa [project, JournalKeys.events, ChildSlots.run, List.filterMap_append,
          List.foldl_append, ChildSlots.step, ChildSlots.prepare_counters] using ih
  | commit _ call source target _ _ ran ih =>
    simpa [JournalKeys.events, ChildSlots.run, List.filterMap_append, List.foldl_append] using
      step_refines call source target seals ih ran

def ownersAt (rows : List JournalKeys.Occurrence) (source : Nat) : List GrossShare.OwnerChoice :=
  (JournalKeys.events rows).filterMap (ChildSlots.project source)

private theorem ownersAt_append (rows : List JournalKeys.Occurrence) (occ : JournalKeys.Occurrence)
    (source : Nat) :
    ownersAt (rows ++ [occ]) source = ownersAt rows source ++ ownersAt [occ] source := by
  simp [ownersAt, JournalKeys.events, List.filterMap_append]

-- Marker provenance supplies the no-repeat-owner condition, per source rather
-- than globally. It does not impose uniqueness on the branch key.
theorem history_owners {seals : Nat → GrossShare.Seal} {rows : List JournalKeys.Occurrence}
    {s : Storage} (history : History seals rows s) (source : Nat) :
    let choices := ownersAt rows source
    (choices.map GrossShare.OwnerChoice.owner).Nodup ∧
      (∀ c ∈ choices, 0 < c.rep ∧ 0 < c.commitment) ∧
      (∀ owner ∈ choices.map GrossShare.OwnerChoice.owner, (s.choice source owner).recorded = true) := by
  induction history with
  | start => simp [ownersAt, JournalKeys.events]
  | frame _ occ frames ih =>
    rw [ownersAt_append]
    cases occ with
    | query => simpa [ownersAt, JournalKeys.events] using ih
    | slot e =>
      cases e with
      | choose => exact False.elim frames
      | other | prepare => simpa [ownersAt, JournalKeys.events, ChildSlots.project, List.filterMap_cons] using ih
  | @commit prior s after ledger h call actual target accept fresh ran ih =>
    obtain ⟨eq, _, _, _⟩ := success ran
    subst after
    rw [ownersAt_append]
    obtain ⟨unique, positive, recorded⟩ := ih
    by_cases same : actual = source
    · subst actual
      have unseen : call.owner ∉ (ownersAt prior source).map GrossShare.OwnerChoice.owner := by
        intro member
        have marked := recorded call.owner member
        rw [fresh] at marked
        cases marked
      simp only [ownersAt, JournalKeys.events, event, input, List.filterMap_cons, List.filterMap_nil,
        ChildSlots.project, ↓reduceIte] at *
      refine ⟨?_, ?_, ?_⟩
      · rw [List.map_append, List.nodup_append]
        refine ⟨unique, by simp, ?_⟩
        intro a member b last
        simp only [List.map_cons, List.map_nil, List.mem_singleton] at last
        subst b
        exact fun same => unseen (same ▸ member)
      · intro c member
        rcases List.mem_append.mp member with earlier | last
        · exact positive c earlier
        · simp only [List.mem_singleton] at last
          subst c
          exact ⟨Nat.pos_of_ne_zero call.coordinatorRep, Nat.pos_of_ne_zero call.importCommitment⟩
      · intro owner member
        by_cases hit : owner = call.owner
        · simp [Storage.record, write, hit]
        · simp only [List.map_append, List.map_cons, List.map_nil, List.mem_append,
            List.mem_singleton, hit, or_false] at member
          simpa [Storage.record, input, write, hit] using recorded owner member
    · simpa [ownersAt, JournalKeys.events, event, input, ChildSlots.project, same, Ne.symm same,
        Storage.record, write] using And.intro unique (And.intro positive recorded)

/-- Committed branch readback and the per-source sum, over one entry per key.
The journal check admits repeated same-source keys and separates source scopes. -/
theorem history_totals {seals : Nat → GrossShare.Seal} {rows : List JournalKeys.Occurrence}
    {s : Storage} (history : History seals rows s) (checked : JournalKeys.check nativeKey rows = true)
    (target : Request) (covered : JournalKeys.scope rows target)
    (denom : 0 < (GrossShare.snapshot (seals target.source)).commitment) :
    let source := ChildSlots.grossSource nativeKey seals target.source
    let choices := ownersAt rows target.source
    let child := nativeKey target
    let localState := GrossShare.state source choices
    let actual := s.counters child
    actual.backing = ((choices.filter fun c => source.childFor c.outcome == child).map
      GrossShare.OwnerChoice.rep).sum ∧
    actual.commitment = GrossShare.cumulative source child choices ∧
    actual.gross = source.observation.bookCash * actual.commitment /
      (source.observation.activeCommitment + source.observation.currentCommitment +
        source.observation.nextCommitment) ∧
    (⟨actual.commitment, actual.gross⟩ : Allocation) =
      Inv11.run (GrossShare.snapshot source.observation) child (choices.map (GrossShare.allocationChoice source)) ∧
    s.assignedCash target.source = Inv12.assignedTotal
      (GrossShare.snapshot source.observation).cash (GrossShare.snapshot source.observation).commitment
      (localState.children.map localState.chosen) := by
  let source := ChildSlots.grossSource nativeKey seals target.source
  let choices := ownersAt rows target.source
  obtain ⟨unique, positive, _⟩ := history_owners history target.source
  have committed : GrossShare.Committed source choices := ⟨denom, unique, positive⟩
  obtain ⟨separate, includes⟩ := JournalKeys.native_certificate checked
  obtain ⟨counters, assigned⟩ := history_refines history
  obtain ⟨atKey, atSource⟩ := ChildSlots.projection separate seals includes target covered
  have keyedPositive : ∀ c ∈ choices.map (GrossShare.keyed source), 0 < c.commitment := by
    intro c member
    obtain ⟨choice, mem, rfl⟩ := List.mem_map.mp member
    exact (positive choice mem).2
  have totals := Inv12.Choices.totals_from_initial (GrossShare.snapshot source.observation).cash
    (GrossShare.snapshot source.observation).commitment _ keyedPositive
  have backing (xs : List GrossShare.OwnerChoice) (child : Nat) :
      (((xs.map (GrossShare.keyed source)).filter fun c => c.child == child).map
        Inv12.Choices.Choice.rep).sum =
        ((xs.filter fun c => source.childFor c.outcome == child).map GrossShare.OwnerChoice.rep).sum := by
    induction xs with
    | nil => rfl
    | cons c rest ih =>
      by_cases hit : source.childFor c.outcome = child <;> simp [GrossShare.keyed, hit, ih]
  dsimp only
  rw [counters, assigned, atKey, atSource]
  obtain ⟨chosen, gross⟩ := GrossShare.derived_share committed (nativeKey target)
  exact ⟨(totals.backingAt _).trans (backing choices _), chosen, gross.trans (by
    change _ = source.observation.bookCash * (GrossShare.state source choices).chosen (nativeKey target) / _
    rw [chosen]),
    GrossShare.agrees_with_inv11 committed _, totals.assignedTotal⟩

#print axioms export_link
#print axioms success
#print axioms step_refines
#print axioms history_refines
#print axioms history_owners
#print axioms history_totals

end Inv11.ChoiceWrites
