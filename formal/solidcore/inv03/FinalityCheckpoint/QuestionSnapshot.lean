import Inv16QuestionMapNonzero
import IndexWriter

namespace Inv03.FinalityCheckpoint

open Inv16FreshRoot Inv16FreshRoot.QuestionMap MaturityLeaf

structure Snapshot where
  deadline : Key
  units : Nat
  frozenId : Nat
  rate : Nat
  start : Nat
  stop : Nat
deriving DecidableEq

private def vacant : Snapshot := ⟨0, 0, 0, 0, 0, 0⟩

structure Registry where
  index : State
  root : Nat
  last : Nat
  stored : Nat → Snapshot

def Registry.read (r : Registry) (fuel q : Nat) :=
  (questionValue r.index r.root fuel q).map r.stored

inductive FeeChange where
  | keep
  | redeem (supply burned : Nat)
  | replace (requested endTime budget granularity : Nat)
  | schedule (deadline : Key)

def FeeChange.allowed (prior : Snapshot) (clock : Nat) : FeeChange → Prop
  | .replace rate stop _ g => 0 < g ∧ (rate = 0 ∨ (prior.deadline = 0 ∧ clock < stop))
  | _ => True

def publish (prior : Snapshot) (op : FeeChange) (clock units frozen : Nat) : Snapshot :=
  let base := { prior with units, frozenId := if frozen = 0 then prior.frozenId else frozen,
                           start := if prior.rate = 0 then prior.start else clock }
  match op with
  | .keep => base
  | .redeem supply burned => {base with rate := prior.rate * (supply - burned) / supply}
  | .schedule deadline => {base with deadline, rate := 0, start := clock, stop := 0}
  | .replace rate stop budget g =>
    let last := min (min stop (2^33 - 1)) (clock + budget / rate)
    let rounded := last - last % g
    let enabled := rate ≠ 0 ∧ clock < rounded
    {base with rate := if enabled then rate else 0, start := clock, stop := if enabled then rounded else 0}

inductive SnapshotHistory : Registry → (Nat → Snapshot) → Prop where
  | fresh : SnapshotHistory ⟨State.empty, 0, 0, fun _ => vacant⟩ (fun _ => vacant)
  | write {r rows idx root} (q : Nat) (op : FeeChange) (clock units frozen old : Nat)
      (hist : SnapshotHistory r rows)
      (lookup : ∃ bound, ∀ fuel ≥ bound, questionValue r.index r.root fuel q = some old)
      (allowed : op.allowed (r.stored old) clock)
      (room : r.last + 1 < 2^64)
      (setRoot : SetNonzero r.index r.root q (r.last + 1) idx root) :
      SnapshotHistory
        ⟨idx, root, r.last + 1, fun k => if k = r.last + 1 then
          publish (r.stored old) op clock units frozen else r.stored k⟩
        (fun k => if k = q then publish (rows q) op clock units frozen else rows k)

theorem snapshot_lookup {r rows} (hist : SnapshotHistory r rows) :
    r.index.Valid ∧ ∃ bound, ∀ fuel ≥ bound, ∀ q, ∃ id,
      questionValue r.index r.root fuel q = some id ∧ id ≤ r.last ∧ r.stored id = rows q := by
  induction hist with
  | fresh =>
    exact ⟨initializedHistoryValid .refl, 0, fun _ _ _ => ⟨0, rfl, Nat.le_refl _, rfl⟩⟩
  | @write r rows idx root q op clock units frozen old hist lookup allowed room setRoot ih =>
    obtain ⟨valid, b, all⟩ := ih
    obtain ⟨bOld, getOld⟩ := lookup
    obtain ⟨validNew, _, _, ⟨bNew, getNew⟩, _⟩ := setRoot.questionUpdate valid
    obtain ⟨id, read, _, same⟩ := all (max b bOld) (Nat.le_max_left ..) q
    rw [getOld _ (Nat.le_max_right ..)] at read
    cases read
    refine ⟨validNew, max b bNew, fun fuel enough k => ?_⟩
    have oldEnough := Nat.le_trans (Nat.le_max_left b bNew) enough
    have newEnough := Nat.le_trans (Nat.le_max_right b bNew) enough
    by_cases target : k = q
    · subst k
      exact ⟨r.last + 1, by simpa using getNew fuel newEnough q, Nat.le_refl _, by simp [same]⟩
    · obtain ⟨prev, found, fits, value⟩ := all fuel oldEnough k
      refine ⟨prev, by simpa [target, found] using getNew fuel newEnough k, by dsimp; omega, ?_⟩
      have disjoint : prev ≠ r.last + 1 := by omega
      simp [disjoint, target, value]

theorem snapshot_root_valid {r rows} (hist : SnapshotHistory r rows) :
    ValidInput r.index.tree r.root := by
  cases hist with
  | fresh => exact Or.inl rfl
  | write _ _ _ _ _ _ prev _ _ _ setter => exact (setter.questionUpdate (snapshot_lookup prev).1).2.1

theorem reached_snapshot_setter {r rows} {idx : State} {root q key stop seedRoot path seedStore}
    (hist : SnapshotHistory r rows)
    (assigned : assignIndex r.index.indices q = some (key, idx.indices))
    (descent : Descent r.index.tree key r.root path stop)
    (seed : insertAtStop r.index.tree stop key (r.last + 1) = some (seedRoot, seedStore))
    (pops : runPops key path.reverse (seedRoot, seedStore) = some (root, idx.tree)) :
    SetNonzero r.index r.root q (r.last + 1) idx root :=
  .success (Nat.succ_ne_zero _) (snapshot_root_valid hist) assigned descent seed pops

theorem selected_snapshot {r rows} (hist : SnapshotHistory r rows) :
    ∃ bound, ∀ fuel ≥ bound, ∀ q, r.read fuel q = some (rows q) := by
  obtain ⟨_, b, all⟩ := snapshot_lookup hist
  refine ⟨b, fun fuel enough q => ?_⟩
  obtain ⟨_, found, _, value⟩ := all fuel enough q
  simp [Registry.read, found, value]

/-- Use the question map's returned snapshot ID for the maturity operands.
The closing prefix is obtained from the successful decoded tree operations. -/
theorem selected_index_write {r rows s root next out before}
    (hist : SnapshotHistory r rows) (q oldId : Nat)
    (lookup : ∃ bound, ∀ fuel ≥ bound, questionValue r.index r.root fuel q = some oldId)
    (newKey : Key) (newUnits : Nat) (freeze : Bool) (others : PrefixRead)
    (run : Inv42.Runs (writerUpdates (r.stored oldId).deadline newKey
      (r.stored oldId).units newUnits false freeze) s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : RetainedRebuild.Model s 25 root before)
    (opening : ∀ c : Key, (MaturityMismatch.sum (MaturityMismatch.through before c)).units =
      others c.toNat + slotRead ⟨(rows q).units, (rows q).deadline.toNat⟩ c.toNat) (cut : Key) :
    r.stored oldId = rows q ∧
    (MaturityPersistence.pinnedPrefix next cut 25 out).map Amounts.units =
      some (others cut.toNat + if freeze then 0 else slotRead ⟨newUnits, newKey.toNat⟩ cut.toNat) := by
  obtain ⟨b, all⟩ := selected_snapshot hist
  obtain ⟨k, get⟩ := lookup
  have observed := all (max b k) (Nat.le_max_left ..) q
  simp [Registry.read, get _ (Nat.le_max_right ..)] at observed
  rw [observed] at run
  exact ⟨observed, live_writer_read _ _ _ _ _ others run empty model opening cut⟩

def materializedUnits (s : Snapshot) (clock : Nat) (fundedSeconds : Nat → Nat) : Option Nat := do
  let stop := min clock s.stop
  if s.rate = 0 ∨ stop ≤ s.start then return s.units
  let before := fundedSeconds s.start
  let after := fundedSeconds stop
  guard (before ≤ after)
  let debit := s.rate * (after - before)
  guard (debit < 2^256 ∧ debit ≤ s.units)
  return s.units - debit

private theorem published_rate (s : Snapshot) (op : FeeChange) (clock units frozen : Nat)
    (prior : s.deadline ≠ 0 → s.rate = 0) (allowed : op.allowed s clock)
    (scheduled : (publish s op clock units frozen).deadline ≠ 0) :
    (publish s op clock units frozen).rate = 0 := by
  cases op with
  | keep => exact prior scheduled
  | redeem supply burned => simp [publish, prior scheduled]
  | schedule => rfl
  | replace rate stop budget g =>
    have active : s.deadline ≠ 0 := scheduled
    have zeroRate : rate = 0 := allowed.2.resolve_right (fun h => active h.1)
    simp [publish, zeroRate]

theorem scheduled_no_stream {r rows} (hist : SnapshotHistory r rows) :
    ∀ q, (rows q).deadline ≠ 0 → (rows q).rate = 0 := by
  induction hist with
  | fresh => intros; rfl
  | @write r rows idx root q op clock units frozen old prior oldRead allowed room setRoot ih =>
    obtain ⟨b, all⟩ := selected_snapshot prior
    obtain ⟨k, get⟩ := oldRead
    have row := all (max b k) (Nat.le_max_left ..) q
    simp [Registry.read, get _ (Nat.le_max_right ..)] at row
    rw [row] at allowed
    intro id
    by_cases same : id = q
    · simpa only [ite_eq_left same] using published_rate (rows q) op clock units frozen (ih q) allowed
    · simpa only [ite_eq_right same] using ih id

theorem scheduled_read_units {r rows} (hist : SnapshotHistory r rows) (q clock : Nat)
    (seconds : Nat → Nat) (scheduled : (rows q).deadline ≠ 0) :
    ∃ bound, ∀ fuel ≥ bound,
      (r.read fuel q).bind (fun s => materializedUnits s clock seconds) = some (rows q).units := by
  obtain ⟨bound, read⟩ := selected_snapshot hist
  exact ⟨bound, fun fuel enough => by
    simp [read fuel enough, materializedUnits, scheduled_no_stream hist q scheduled]⟩

theorem scheduled_freeze_read {r rows s root next out before}
    (hist : SnapshotHistory r rows) (q oldId clock : Nat) (seconds : Nat → Nat)
    (scheduled : (rows q).deadline ≠ 0)
    (lookup : ∃ bound, ∀ fuel ≥ bound, questionValue r.index r.root fuel q = some oldId)
    (others : PrefixRead)
    (run : Inv42.Runs (writerUpdates (r.stored oldId).deadline (r.stored oldId).deadline
      (r.stored oldId).units (r.stored oldId).units false true) s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : RetainedRebuild.Model s 25 root before)
    (opening : ∀ c : Key, (MaturityMismatch.sum (MaturityMismatch.through before c)).units =
      others c.toNat + slotRead ⟨(rows q).units, (rows q).deadline.toNat⟩ c.toNat) :
    materializedUnits (r.stored oldId) clock seconds = some (rows q).units ∧
    ∀ cut, (MaturityPersistence.pinnedPrefix next cut 25 out).map Amounts.units = some (others cut.toNat) := by
  have result := selected_index_write hist q oldId lookup _ _ true others run empty model opening
  refine ⟨?_, fun cut => by simpa using (result cut).2⟩
  rw [(result 0).1]
  simp [materializedUnits, scheduled_no_stream hist q scheduled]

#print axioms scheduled_freeze_read

example : let s : Snapshot := ⟨0, 25, 0, 3, 2, 8⟩
    materializedUnits s 7 id = some 10 ∧
    materializedUnits (publish s (.schedule 12) 7 10 0) 15 id = some 10 := by decide

#print axioms scheduled_no_stream
#print axioms scheduled_read_units

theorem fresh_question_example (q other : Nat) (distinct : other ≠ q) :
    ∃ r rows, SnapshotHistory r rows ∧ ∃ bound, ∀ fuel ≥ bound,
      r.read fuel q = some ⟨3, 7, 0, 0, 1, 0⟩ ∧ r.read fuel other = some vacant := by
  let idx : State := ⟨⟨1, fun id => if id = q then 1 else 0⟩,
    ⟨1, fun row => if row = 1 then ⟨1, 1, 0, 0, 0⟩ else ⟨0, 0, 0, 0, 0⟩⟩⟩
  have insert : SetNonzero State.empty 0 q 1 idx 1 :=
    .success (key := 1) (stop := 0) (seedRoot := 1) (path := []) (seedStore := idx.tree)
      (by decide) (Or.inl rfl) rfl (.stop (by simp [stopsHere])) rfl rfl
  have hist := SnapshotHistory.write q (.schedule 3) 1 7 0 0 .fresh ⟨0, fun _ _ => rfl⟩ (by trivial) (by decide) insert
  obtain ⟨b, read⟩ := selected_snapshot hist
  refine ⟨_, _, hist, b, fun fuel enough => ?_⟩
  exact ⟨by simpa [publish, vacant] using read fuel enough q,
    by simpa [distinct] using read fuel enough other⟩

#print axioms reached_snapshot_setter
#print axioms fresh_question_example
#print axioms selected_index_write
#print axioms snapshot_lookup
#print axioms selected_snapshot

end Inv03.FinalityCheckpoint
