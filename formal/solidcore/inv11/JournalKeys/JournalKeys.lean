import Journal

namespace Inv11.JournalKeys

set_option autoImplicit false

open ChildSlots
open GrossShare (Seal)

structure Query where
  request : Request
  parentCash : Nat

inductive Occurrence where
  | slot (event : Event)
  | query (read : Query)

def Occurrence.request : Occurrence → Option Request
  | .slot event => event.request
  | .query read => some read.request

def events (history : List Occurrence) : List Event :=
  history.filterMap fun
    | .slot event => some event
    | .query _ => none

def scope (history : List Occurrence) (request : Request) : Prop :=
  request ∈ history.filterMap Occurrence.request

/-- Each row retains its occurrence, including repeated keys and requests. -/
def ownership (key : Key) (history : List Occurrence) : List (Nat × Nat) :=
  (history.filterMap Occurrence.request).map fun request => (key request, request.source)

def check (key : Key) (history : List Occurrence) : Bool :=
  let rows := ownership key history
  rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2

theorem check_separate {key : Key} {history : List Occurrence}
    (checked : check key history = true) : Separate key (scope history) := by
  intro a b ha hb different same
  have row (r : Request) (hr : scope history r) :
      (key r, r.source) ∈ ownership key history :=
    List.mem_map.mpr ⟨r, hr, rfl⟩
  have compatible := List.all_eq_true.mp
    (List.all_eq_true.mp checked _ (row a ha)) _ (row b hb)
  simp [same, different] at compatible

theorem same_source_alias {key : Key} {history : List Occurrence} {a b : Request}
    (checked : check key history = true) (ha : scope history a) (hb : scope history b)
    (sameKey : key a = key b) :
    a.source = b.source ∧
      ∀ seals : Nat → Seal, (ChildSlots.run key seals (events history)).counters (key a) =
        (ChildSlots.run key seals (events history)).counters (key b) := by
  refine ⟨?_, fun seals => congrArg (ChildSlots.run key seals (events history)).counters sameKey⟩
  by_contra different
  exact check_separate checked a b ha hb different sameKey

theorem prefix_covered (before after : List Occurrence) :
    Covered (scope (before ++ after)) (events before) := by
  intro event member request found
  obtain ⟨occ, inBefore, projected⟩ := List.mem_filterMap.mp member
  cases occ with
  | query => simp at projected
  | slot actual =>
    cases Option.some.inj projected
    exact List.mem_filterMap.mpr ⟨.slot event, List.mem_append_left _ inBefore, found⟩

theorem native_certificate {history : List Occurrence} (checked : check nativeKey history = true) :
    Separate nativeKey (scope history) ∧ Covered (scope history) (events history) :=
  ⟨check_separate checked, by simpa using prefix_covered history []⟩

theorem query_covered (before after : List Occurrence) (read : Query) :
    scope (before ++ .query read :: after) read.request :=
  List.mem_filterMap.mpr ⟨.query read, List.mem_append_right _ (List.mem_cons_self ..), rfl⟩

private theorem slot_covered (before after : List Occurrence) (event : Event)
    {r : Request} (found : event.request = some r) :
    scope (before ++ .slot event :: after) r :=
  List.mem_filterMap.mpr ⟨.slot event, List.mem_append_right _ (List.mem_cons_self ..), found⟩

/-- A published storage read at the query cut, on the same coordinator as the fold. -/
def Query.Observed (read : Query) (seals : Nat → Seal) (before : List Occurrence) : Prop :=
  read.parentCash = ((ChildSlots.run nativeKey seals (events before)).counters (nativeKey read.request)).gross

theorem gross_readback (before after : List Occurrence) (read : Query) (seals : Nat → Seal)
    (checked : check nativeKey (before ++ .query read :: after) = true)
    (observed : read.Observed seals before)
    (committed : GrossShare.Committed (grossSource nativeKey seals read.request.source)
      ((events before).filterMap (project read.request.source))) :
    let source := grossSource nativeKey seals read.request.source
    let choices := (events before).filterMap (project read.request.source)
    let k := GrossShare.cumulative source (nativeKey read.request) choices
    read.parentCash = source.observation.bookCash * k /
      (source.observation.activeCommitment + source.observation.currentCommitment +
        source.observation.nextCommitment) ∧
    (⟨k, read.parentCash⟩ : Allocation) =
      Inv11.run (GrossShare.snapshot source.observation) (nativeKey read.request)
        (choices.map (GrossShare.allocationChoice source)) := by
  have sep : Separate nativeKey (scope (before ++ .query read :: after)) := check_separate checked
  have covered := prefix_covered before (.query read :: after)
  have target := query_covered before after read
  have projected := (projection sep seals covered read.request target).1
  obtain ⟨chosen, gross⟩ := GrossShare.derived_share committed (nativeKey read.request)
  dsimp only
  unfold Query.Observed at observed
  rw [projected] at observed
  exact ⟨observed.trans gross, by
    rw [← chosen, observed]
    exact GrossShare.agrees_with_inv11 committed _⟩

/-- The coordinator's prepared shortcut keeps the original slot, even for an sameKey. -/
theorem coordinator_reuse (before after : List Occurrence) (event : Event)
    (seals : Nat → Seal) {r installed : Request} (found : event.request = some r)
    (checked : check nativeKey (before ++ .slot event :: after) = true)
    (prepared : (ChildSlots.run nativeKey seals (events before)).preparedBy (nativeKey r) = some installed) :
    installed.source = r.source :=
  prepared_owner (check_separate checked) (provenance seals (prefix_covered before _))
    (slot_covered before after event found) prepared

open Inv12.Journal (Trace Valid InventoryRun)

theorem journal_valid {trace : Trace} {history : List Occurrence}
    (valid : Valid trace (fun _ => True)) (aligned : events history = trace.events) :
    Valid trace (scope history) := by
  refine { valid with covered := ?_ }
  rw [← aligned]
  simpa using prefix_covered history []

theorem journal_funding {trace : Trace} {history : List Occurrence} {remainder : List Inv12.FullAllocation.Liability}
    (valid : Valid trace (fun _ => True)) (aligned : events history = trace.events)
    (checked : check nativeKey history = true)
    (inventory : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (covered : scope history target) (source : target.source = trace.source) :
    Inv12.Journal.fundingWrite trace nativeKey =
      Inv12.RecoveryBoundary.initialNeutral
        (Inv12.Journal.boundary (journal_valid valid aligned) nativeKey inventory) :=
  Inv12.Journal.funding_amount (journal_valid valid aligned) (check_separate checked)
    inventory target covered source

#print axioms check_separate
#print axioms same_source_alias
#print axioms prefix_covered
#print axioms native_certificate
#print axioms query_covered
#print axioms gross_readback
#print axioms coordinator_reuse
#print axioms journal_valid
#print axioms journal_funding

end Inv11.JournalKeys
