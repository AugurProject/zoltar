import GrossShare
import SolidCore.Solidity.Interpreter

namespace Inv11.ChildSlots

set_option autoImplicit false

open GrossShare (Seal OwnerChoice snapshot)
open SolidCore.Solidity.Source (keccakWord wordToBytesBE)

structure Request where
  source : Nat
  outcome : Nat
deriving DecidableEq

def nativeKey (request : Request) : Nat :=
  keccakWord (wordToBytesBE 32 request.source ++ wordToBytesBE 32 request.outcome) % 2^248

-- Positive fork time and readiness are observations on the canonical pool/Zoltar pair.
def nativeDomain (inScope : Request → Prop) (forkTime : Nat → Nat)
    (ready : Nat → Prop) (r : Request) : Prop :=
  inScope r ∧ r.source < 2^248 ∧ r.outcome < 2^256 ∧ 0 < forkTime r.source ∧ ready r.source

abbrev Key := Request → Nat

-- The domain includes requests taking the prepared shortcut, with raw uint256 outcomes.
def Separate (key : Key) (domain : Request → Prop) : Prop :=
  ∀ a b, domain a → domain b → a.source ≠ b.source → key a ≠ key b

inductive Event where
  | prepare (request : Request)
  | choose (source : Nat) (choice : OwnerChoice)
  | other

def Event.request : Event → Option Request
  | .prepare request => some request
  | .choose source choice => some ⟨source, choice.outcome⟩
  | .other => none

def Covered (domain : Request → Prop) (events : List Event) : Prop :=
  ∀ event ∈ events, ∀ request, event.request = some request → domain request

structure Counters where
  backing : Nat
  commitment : Nat
  gross : Nat
deriving DecidableEq

structure Storage where
  preparedBy : Nat → Option Request
  counters : Nat → Counters
  assigned : Nat → Nat

def initial : Storage := ⟨fun _ => none, fun _ => ⟨0, 0, 0⟩, fun _ => 0⟩

def write {α : Type} (read : Nat → α) (key : Nat) (value : α) : Nat → α :=
  fun k => if k = key then value else read k

def prepare (key : Key) (storage : Storage) (request : Request) : Storage :=
  let child := key request
  if (storage.preparedBy child).isSome then storage else
    { storage with preparedBy := write storage.preparedBy child (some request) }

def allocate (key : Key) (seals : Nat → Seal) (storage : Storage)
    (source : Nat) (choice : OwnerChoice) : Storage :=
  let child := key ⟨source, choice.outcome⟩
  let fork := snapshot (seals source)
  let prior := storage.counters child
  let commitment := Inv12.addChoice prior.commitment choice.commitment
  let gross := Inv12.grossCash fork.cash commitment fork.commitment
  { storage with
    counters := write storage.counters child ⟨prior.backing + choice.rep, commitment, gross⟩
    assigned := write storage.assigned source
      (Inv12.assignDelta (storage.assigned source) prior.gross gross) }

def step (key : Key) (seals : Nat → Seal) (storage : Storage) : Event → Storage
  | .prepare request => prepare key storage request
  | .choose source choice =>
      allocate key seals (prepare key storage ⟨source, choice.outcome⟩) source choice
  | .other => storage

def run (key : Key) (seals : Nat → Seal) (events : List Event) : Storage :=
  events.foldl (step key seals) initial

def project (source : Nat) : Event → Option OwnerChoice
  | .choose actual choice => if actual = source then some choice else none
  | _ => none

def grossSource (key : Key) (seals : Nat → Seal) (source : Nat) : GrossShare.Source :=
  ⟨seals source, fun outcome => key ⟨source, outcome⟩⟩

@[simp] theorem prepare_counters (key : Key) (s : Storage) (request : Request) :
    (prepare key s request).counters = s.counters ∧ (prepare key s request).assigned = s.assigned := by
  simp [prepare]
  split <;> simp

private theorem run_append (key : Key) (seals : Nat → Seal) (events : List Event) (event : Event) :
    run key seals (events ++ [event]) = step key seals (run key seals events) event := by
  simp [run, List.foldl_append]

private theorem prepare_at (key : Key) (s : Storage) (r : Request) (child : Nat) :
    (prepare key s r).preparedBy child = if child = key r then
      (s.preparedBy child).or (some r) else s.preparedBy child := by
  by_cases same : child = key r
  · subst child
    cases h : s.preparedBy (key r) <;> simp [prepare, write, h]
  · cases h : s.preparedBy (key r) <;> simp [prepare, write, same, h]

def Provenance (key : Key) (domain : Request → Prop) (s : Storage) : Prop :=
  ∀ child r, s.preparedBy child = some r → domain r ∧ child = key r

theorem provenance {key : Key} {domain : Request → Prop} (seals : Nat → Seal)
    {events : List Event} (covered : Covered domain events) :
    Provenance key domain (run key seals events) := by
  have preserve (s : Storage) (p : Provenance key domain s) (r : Request) (hr : domain r) :
      Provenance key domain (prepare key s r) := by
    intro child installed
    rw [prepare_at]
    by_cases same : child = key r
    · subst child
      simp only [↓reduceIte]
      cases h : s.preparedBy (key r) with
      | none =>
        intro eq
        have equal : r = installed := by simpa [h] using eq
        exact ⟨equal ▸ hr, congrArg key equal⟩
      | some prior =>
        intro eq
        have equal : prior = installed := by simpa [h] using eq
        exact p _ _ (equal ▸ h)
    · simpa [same] using p child installed
  unfold run
  induction events using List.reverseRecOn with
  | nil => simp [Provenance, initial]
  | append_singleton rest event ih =>
    have prior := ih (fun e h => covered e (by simp [h]))
    have last := covered event (by simp)
    rw [List.foldl_append]
    cases event with
    | prepare r => exact preserve _ prior r (last r rfl)
    | choose source choice => exact preserve _ prior _ (last _ rfl)
    | other => exact prior

theorem prepared_owner {key : Key} {domain : Request → Prop} {s : Storage}
    (separate : Separate key domain) (p : Provenance key domain s)
    {r installed : Request} (hr : domain r) (reuse : s.preparedBy (key r) = some installed) :
    installed.source = r.source := by
  obtain ⟨installedIn, same⟩ := p _ _ reuse
  by_contra unequal
  exact separate installed r installedIn hr unequal same.symm

theorem prepare_keeps_owner {key : Key} {domain : Request → Prop} {s : Storage}
    (separate : Separate key domain) (p : Provenance key domain s)
    {r : Request} (hr : domain r) :
    ∃ installed, (prepare key s r).preparedBy (key r) = some installed ∧
      installed.source = r.source := by
  rw [prepare_at, ite_eq_left rfl]
  cases h : s.preparedBy (key r) with
  | none => exact ⟨r, rfl, rfl⟩
  | some installed => exact ⟨installed, rfl, prepared_owner separate p hr h⟩

theorem foreign_step_frame {key : Key} {domain : Request → Prop}
    (separate : Separate key domain) (seals : Nat → Seal) (s : Storage)
    {target : Request} (targetIn : domain target) {event : Event}
    {r : Request} (request : event.request = some r) (inDomain : domain r)
    (foreign : target.source ≠ r.source) :
    (step key seals s event).preparedBy (key target) = s.preparedBy (key target) ∧
    (step key seals s event).counters (key target) = s.counters (key target) ∧
    (step key seals s event).assigned target.source = s.assigned target.source := by
  have different := separate target r targetIn inDomain foreign
  cases event with
  | other => simp [Event.request] at request
  | prepare q =>
    have eq : q = r := Option.some.inj request
    subst r
    simp [step, prepare_at, different]
  | choose source choice =>
    have eq : (⟨source, choice.outcome⟩ : Request) = r := Option.some.inj request
    subst r
    simp [step, allocate, write, prepare_at, different, foreign]

def view (s : Inv12.Choices.State) (child : Nat) : Counters :=
  ⟨s.backing child, s.chosen child, s.gross child⟩

private theorem state_append (source : GrossShare.Source) (choices : List OwnerChoice)
    (choice : OwnerChoice) :
    GrossShare.state source (choices ++ [choice]) =
      Inv12.Choices.step (snapshot source.observation).cash (snapshot source.observation).commitment
        (GrossShare.state source choices) (GrossShare.keyed source choice) := by
  simp [GrossShare.state, Inv12.Choices.run, List.foldl_append]

theorem projection {key : Key} {domain : Request → Prop} (separate : Separate key domain)
    (seals : Nat → Seal) {events : List Event} (covered : Covered domain events) (target : Request)
    (targetIn : domain target) :
    let localState := GrossShare.state (grossSource key seals target.source)
      (events.filterMap (project target.source))
    (run key seals events).counters (key target) = view localState (key target) ∧
    (run key seals events).assigned target.source = localState.assigned := by
  induction events using List.reverseRecOn generalizing target with
  | nil => exact ⟨rfl, rfl⟩
  | append_singleton rest event ih =>
    have prior := ih (fun e h => covered e (by simp [h]))
    obtain ⟨counters, assigned⟩ := prior target targetIn
    have last := covered event (by simp)
    dsimp only
    rw [run_append, List.filterMap_append]
    cases event with
    | other => simpa [step, project, List.filterMap_cons] using And.intro counters assigned
    | prepare r => simpa [step, project, List.filterMap_cons] using And.intro counters assigned
    | choose source choice =>
      by_cases same : source = target.source
      · subst source
        have atActual := (prior ⟨target.source, choice.outcome⟩ (last _ rfl)).1
        simp only [List.filterMap_cons, project, ↓reduceIte, List.filterMap_nil, state_append]
        by_cases hit : key target = key ⟨target.source, choice.outcome⟩ <;>
          simp [step, allocate, write, hit, atActual, counters, assigned, view,
            Inv12.Choices.step, Inv12.Choices.write, GrossShare.keyed, grossSource]
      · have frame := foreign_step_frame separate seals (run key seals rest)
          targetIn (rfl : (Event.choose source choice).request = some ⟨source, choice.outcome⟩)
          (last _ rfl) (Ne.symm same)
        simpa [project, same] using And.intro (frame.2.1.trans counters) (frame.2.2.trans assigned)

theorem fresh_slot_zero (key : Key) (seals : Nat → Seal) (events : List Event) (child : Nat)
    (unprepared : (run key seals events).preparedBy child = none) :
    (run key seals events).counters child = ⟨0, 0, 0⟩ := by
  induction events using List.reverseRecOn with
  | nil => rfl
  | append_singleton rest event ih =>
    rw [run_append] at unprepared ⊢
    cases event with
    | other => exact ih unprepared
    | prepare r =>
      simp only [step, prepare_counters] at ⊢
      apply ih
      rw [step, prepare_at] at unprepared
      split at unprepared
      · cases h : (run key seals rest).preparedBy child <;> simp [h] at unprepared
      · exact unprepared
    | choose source choice =>
      let r : Request := ⟨source, choice.outcome⟩
      change (prepare key (run key seals rest) r).preparedBy child = none at unprepared
      rw [prepare_at] at unprepared
      by_cases hit : child = key r
      · simp only [hit, ↓reduceIte] at unprepared
        cases h : (run key seals rest).preparedBy (key r) <;> simp [h] at unprepared
      · simp only [hit, ↓reduceIte] at unprepared
        have different : child ≠ key ⟨source, choice.outcome⟩ := hit
        simpa [step, allocate, write, different] using ih unprepared

theorem clean_before_choices {key : Key} {domain : Request → Prop}
    (separate : Separate key domain) (seals : Nat → Seal) {events : List Event}
    (covered : Covered domain events) {target : Request} (targetIn : domain target)
    (noChoices : events.filterMap (project target.source) = []) :
    (run key seals events).counters (key target) = ⟨0, 0, 0⟩ ∧
    (run key seals events).assigned target.source = 0 := by
  have projected := projection separate seals covered target targetIn
  rw [noChoices] at projected
  exact projected

theorem native_gross_share {inScope : Request → Prop} {forkTime : Nat → Nat} {ready : Nat → Prop}
    (separate : Separate nativeKey (nativeDomain inScope forkTime ready))
    (seals : Nat → Seal) {events : List Event}
    (covered : Covered (nativeDomain inScope forkTime ready) events)
    {target : Request} (targetIn : nativeDomain inScope forkTime ready target)
    (committed : GrossShare.Committed (grossSource nativeKey seals target.source)
      (events.filterMap (project target.source))) :
    let source := grossSource nativeKey seals target.source
    let choices := events.filterMap (project target.source)
    let k := GrossShare.cumulative source (nativeKey target) choices
    let actual := (run nativeKey seals events).counters (nativeKey target)
    actual.commitment = k ∧
    actual.gross = source.observation.bookCash * k /
      (source.observation.activeCommitment + source.observation.currentCommitment +
        source.observation.nextCommitment) ∧
    (⟨actual.commitment, actual.gross⟩ : Allocation) =
      Inv11.run (snapshot source.observation) (nativeKey target)
        (choices.map (GrossShare.allocationChoice source)) := by
  dsimp only
  rw [(projection separate seals covered target targetIn).1]
  obtain ⟨chosen, gross⟩ := GrossShare.derived_share committed (nativeKey target)
  exact ⟨chosen, gross, GrossShare.agrees_with_inv11 committed (nativeKey target)⟩

private def exampleKey (r : Request) : Nat := r.source * 2 + r.outcome % 2

theorem example_separation : Separate exampleKey (fun _ => True) := by
  intro a b _ _ distinct equal
  unfold exampleKey at equal
  omega

theorem interleaved_example :
    let seals : Nat → Seal := fun n => ⟨n + 2, 1, 2, 1⟩
    let x : Request := ⟨1, 0⟩
    let y : Request := ⟨2, 0⟩
    let beforeChoices := [Event.prepare x, .choose 2 ⟨20, 0, 9, 3⟩]
    let history := beforeChoices ++ [.choose 1 ⟨11, 0, 7, 1⟩, .prepare x, .choose 1 ⟨12, 0, 8, 1⟩]
    (run exampleKey seals beforeChoices).counters (exampleKey x) = ⟨0, 0, 0⟩ ∧
    (run exampleKey seals history).preparedBy (exampleKey x) = some x ∧
    (run exampleKey seals history).counters (exampleKey x) = ⟨15, 2, 1⟩ ∧
    (run exampleKey seals history).counters (exampleKey y) = ⟨9, 3, 3⟩ ∧
    (run exampleKey seals history).assigned 1 = 1 ∧ (run exampleKey seals history).assigned 2 = 3 :=
  by decide

set_option maxRecDepth 8192 in
set_option maxHeartbeats 4000000 in
theorem native_key_example :
    nativeKey ⟨2^247 + 1, 2^255 + 2⟩ =
      0x2ed584549e2fcfa354091123042c5487c468cb10969a069fd0d9f5bed4d836 := by
  decide +kernel

#print axioms prepare_counters
#print axioms provenance
#print axioms prepared_owner
#print axioms prepare_keeps_owner
#print axioms foreign_step_frame
#print axioms projection
#print axioms fresh_slot_zero
#print axioms clean_before_choices
#print axioms native_gross_share
#print axioms example_separation
#print axioms interleaved_example
#print axioms native_key_example

end Inv11.ChildSlots
