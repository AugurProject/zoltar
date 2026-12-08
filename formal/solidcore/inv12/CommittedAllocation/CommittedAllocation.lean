import PendingHistory
import ChoiceWrites
import FirstFunding

namespace Inv12.CommittedAllocation

set_option autoImplicit false

open Inv11
open Inv11.ChoiceWrites (execute input export_link)
open Inv11.JournalKeys (Occurrence events)
open ChildSlots (Request nativeKey)
open Journal (Entry Win)
open FullAllocation (Liability unchosen weight)

structure Cut where
  source : Nat
  forkTime : Nat
  time : Nat
  index : FreezeInventory.Index
  roots : FreezeInventory.Roots index
  installed : Option FreezeInventory.Install
  lots : List Journal.Lot
  cohort : FreezeInventory.CohortRead index installed lots
  reads : FreezeInventory.Reads index
  otherSeals : Nat → GrossShare.Seal
  bidAt : ClaimOrder.Path → Option Nat

def Cut.inventory (c : Cut) : Journal.Cut :=
  FreezeInventory.cut c.roots c.installed c.lots c.reads.sealedCash

def Cut.trace (c : Cut) (prior : List Occurrence) (entries : List Entry)
    (recovery : FirstFunding.Recovery) : Journal.Trace :=
  ⟨c.source, c.inventory, c.forkTime, c.time, recovery.time, events prior, entries,
    c.otherSeals, c.bidAt⟩

def Cut.seals (c : Cut) : Nat → GrossShare.Seal :=
  (c.trace [] [] ⟨0, 0, 0, 0⟩).seals

structure State (scope : PendingHistory.Scope) where
  ledger : ExportInventory.Storage
  pending : PendingHistory.Storage scope
  registrations : List (Nat × Nat)
  wins : List Win
  coordinator : ChoiceWrites.Storage
  chosen : List Nat
  pieces : List Liability
  delivered : List Nat

/-- Only the prefix at the freeze is seeded. A pre-freeze delivery is
represented in an ordinary position and cannot also be a surviving cut lot. -/
structure AtCut {scope : PendingHistory.Scope} (c : Cut)
    (clearing : PendingHistory.Clearing scope) (prior : List Occurrence)
    (s : State scope) : Prop where
  ownerSlots : ExportInventory.FreezeSlots c.roots (FreezeInventory.installedId c.installed) s.ledger
  pendingHistory : PendingHistory.History clearing s.pending s.registrations s.wins
  coordinatorHistory : ChoiceWrites.History c.seals prior s.coordinator
  noSourceRequest : ∀ event ∈ events prior, ∀ request, event.request = some request →
    request.source ≠ c.source
  emptyChosen : s.chosen = []
  allPieces : s.pieces = c.inventory.inventory.pieces
  emptyDelivered : s.delivered = []
  preFreezeWins : ∀ win ∈ s.wins, win.piece ∉ s.pieces
  forkExists : 0 < c.forkTime
  forkBeforeFreeze : c.forkTime ≤ c.time

/-- One committed suffix. A positive claim advances both views in one
constructor, and a choice feeds the same export return to the checked
coordinator machine. No constructor commits a source recovery. -/
inductive Stream {scope : PendingHistory.Scope} (c : Cut)
    (clearing : PendingHistory.Clearing scope) : State scope → List Entry → State scope → Prop where
  | done (s) : Stream c clearing s [] s
  | move {s last rest time ledger pending id owner filled} (win : Win)
      (claim : PendingHistory.FirstClaim s.pending pending id owner)
      (winning : PendingHistory.WinningRead clearing win id owner filled)
      (move : ExportInventory.Move s.ledger ledger win)
      (unexported : win.piece.owner ∉ s.chosen)
      (member : win.piece ∈ s.pieces) (fresh : win.bid ∉ s.delivered)
      (path : c.bidAt win.receipt.path = some win.bid)
      (tail : Stream c clearing { s with
        ledger := ledger
        pending := pending
        wins := win :: s.wins
        delivered := win.bid :: s.delivered } rest last) :
      Stream c clearing s (⟨time, .materialize win⟩ :: rest) last
  | zero {s last rest time pending id owner filled}
      (claim : PendingHistory.FirstClaim s.pending pending id owner)
      (readback : PendingHistory.ZeroRead clearing id filled)
      (tail : Stream c clearing { s with pending := pending } rest last) :
      Stream c clearing s (⟨time, .frame⟩ :: rest) last
  | register {s last rest time pending id owner}
      (call : PendingHistory.Registration s.pending pending id owner)
      (tail : Stream c clearing { s with
        pending := pending
        registrations := (id, owner) :: s.registrations } rest last) :
      Stream c clearing s (⟨time, .frame⟩ :: rest) last
  | choose {s last rest time ledger coordinator target accept} (call : ExportInventory.ChoiceCall s.ledger)
      (guard : s.pending.counter call.owner = call.pending)
      (piece : ∀ p ∈ s.pieces, p.owner = call.owner → ∀ id, p.bid = some id →
        s.pending.bidder id = some p.owner ∧ clearing.piece id = some p ∧ 0 < clearing.fill id)
      (unexported : call.owner ∉ s.chosen)
      (frame : ∀ other, other ≠ call.owner → ledger.k other = s.ledger.k other)
      (fresh : (s.coordinator.choice c.source call.owner).recorded = false)
      (exec : execute (input call c.source target c.seals) accept s.coordinator = some coordinator)
      (openWindow : SourceGuard.choose time (SourceGuard.deadline c.forkTime))
      (tail : Stream c clearing { s with
        ledger := ledger
        coordinator := coordinator
        chosen := call.owner :: s.chosen
        pieces := unchosen call.owner s.pieces } rest last) :
      Stream c clearing s (⟨time, .choose call.read⟩ :: rest) last
  | foreign {s last rest time source coordinator target accept foreignLedger}
      (call : ExportInventory.ChoiceCall foreignLedger) (different : source ≠ c.source)
      (fresh : (s.coordinator.choice source call.owner).recorded = false)
      (exec : execute (input call source target c.seals) accept s.coordinator = some coordinator)
      (tail : Stream c clearing { s with coordinator := coordinator } rest last) :
      Stream c clearing s (⟨time, .foreignChoice source call.read.record⟩ :: rest) last
  | frame {s last rest} (entry : Entry)
      (kind : match entry.action with | .frame | .prepare _ => True | _ => False)
      (tail : Stream c clearing s rest last) :
      Stream c clearing s (entry :: rest) last

def slots (c : Cut) (entries : List Entry) : List Occurrence :=
  entries.map (.slot ∘ Entry.slots c.source)

theorem Stream.inventory {scope : PendingHistory.Scope} {c : Cut}
    {clearing : PendingHistory.Clearing scope} {s last : State scope} {entries : List Entry}
    (stream : Stream c clearing s entries last)
    (pending : PendingHistory.History clearing s.pending s.registrations s.wins)
    (landed : ∀ win ∈ s.wins, win.piece ∈ s.pieces → win.bid ∈ s.delivered) :
    ExportInventory.Execution s.ledger s.chosen s.pieces s.delivered entries last.pieces := by
  induction stream with
  | done => exact .done
  | move win claim winning move unexported member fresh _ _ ih =>
    refine .move win move unexported member fresh (ih (.win win pending claim winning) ?_)
    intro w mem piece
    rcases List.mem_cons.mp mem with rfl | prior
    · exact List.mem_cons_self
    · exact List.mem_cons_of_mem _ (landed w prior piece)
  | zero claim readback _ ih =>
    exact .frame _ trivial (fun _ => rfl) (ih (.zero pending claim readback) landed)
  | register call _ ih =>
    exact .frame _ trivial (fun _ => rfl) (ih (.register pending call) landed)
  | choose call guard piece unexported frame _ _ _ _ ih =>
    refine .choose call (PendingHistory.pendingAtExport call pending ⟨guard, piece, landed⟩)
      unexported frame (ih pending ?_)
    exact fun w mem p => landed w mem (List.mem_filter.mp p).1
  | foreign _ _ _ _ _ ih =>
    exact .frame _ trivial (fun _ => rfl) (ih pending landed)
  | frame entry kind _ ih =>
    refine .frame entry ?_ (fun _ => rfl) (ih pending landed)
    rcases entry with ⟨_, action⟩
    cases action <;> trivial

theorem Stream.writes {scope : PendingHistory.Scope} {c : Cut}
    {clearing : PendingHistory.Clearing scope} {s last : State scope} {entries : List Entry}
    (stream : Stream c clearing s entries last) {prior : List Occurrence}
    (before : ChoiceWrites.History c.seals prior s.coordinator) :
    ChoiceWrites.History c.seals (prior ++ slots c entries) last.coordinator := by
  induction stream generalizing prior with
  | done => simpa [slots] using before
  | move _ _ _ _ _ _ _ _ _ ih
  | zero _ _ _ ih
  | register _ _ ih =>
    simpa [slots, Entry.slots, List.append_assoc] using ih (.frame before (.slot .other) trivial)
  | @choose s last rest time ledger coordinator target accept call _ _ _ _ fresh exec _ _ ih =>
    have step := ChoiceWrites.History.commit before call c.source target accept fresh exec
    rw [export_link call c.source target time c.seals] at step
    simpa [slots, List.append_assoc] using ih step
  | @foreign s last rest time source coordinator target accept foreignLedger call _ fresh exec _ ih =>
    have step := ChoiceWrites.History.commit before call source target accept fresh exec
    change ChoiceWrites.History c.seals
      (prior ++ [.slot (ChildSlots.Event.choose source call.read.record)]) coordinator at step
    simpa [slots, Entry.slots, List.append_assoc] using ih step
  | frame entry kind _ ih =>
    have frames : match Occurrence.slot (entry.slots c.source) with
      | .slot (.choose ..) => False | _ => True := by
      rcases entry with ⟨_, action⟩
      cases action <;> trivial
    simpa [slots, List.append_assoc] using ih (.frame before _ frames)

theorem Stream.localReads {scope : PendingHistory.Scope} {c : Cut}
    {clearing : PendingHistory.Clearing scope} {s last : State scope} {entries : List Entry}
    (stream : Stream c clearing s entries last) :
    (∀ time read, Entry.mk time (.choose read) ∈ entries →
      SourceGuard.choose time (SourceGuard.deadline c.forkTime)) ∧
    (∀ source record time, Entry.mk time (.foreignChoice source record) ∈ entries → source ≠ c.source) ∧
    (∀ time win, Entry.mk time (.materialize win) ∈ entries → c.bidAt win.receipt.path = some win.bid) := by
  induction stream with
  | done => simp
  | move _ _ _ _ _ _ _ path _ ih =>
    refine ⟨by simpa using ih.1, by simpa using ih.2.1, ?_⟩
    intro time win mem
    rcases List.mem_cons.mp mem with equal | later
    · cases equal
      exact path
    · exact ih.2.2 _ _ later
  | zero _ _ _ ih | register _ _ ih => simpa using ih
  | choose _ _ _ _ _ _ _ window _ ih =>
    refine ⟨?_, by simpa using ih.2.1, by simpa using ih.2.2⟩
    intro time read mem
    rcases List.mem_cons.mp mem with equal | later
    · cases equal
      exact window
    · exact ih.1 _ _ later
  | foreign _ different _ _ _ ih =>
    refine ⟨by simpa using ih.1, ?_, by simpa using ih.2.2⟩
    intro source record time mem
    rcases List.mem_cons.mp mem with equal | later
    · cases equal
      exact different
    · exact ih.2.1 _ _ _ later
  | frame entry kind _ ih =>
    rcases entry with ⟨_, action⟩
    cases action <;> first | exact False.elim kind | simpa using ih

private theorem slotEvents (c : Cut) (prior : List Occurrence) (entries : List Entry)
    (r : FirstFunding.Recovery) :
    events (prior ++ slots c entries) = (c.trace prior entries r).events := by
  simp only [events, List.filterMap_append, Cut.trace, Journal.Trace.events, slots, List.filterMap_map]
  induction entries with
  | nil => rfl
  | cons entry rest _ =>
    -- Lean 4.36 simplifies the composed projection of the tail, so close it directly.
    simp only [List.filterMap_cons, Function.comp_apply, List.map_cons]
    simp

private theorem noChoiceAssigned (seals : Nat → GrossShare.Seal) (source : Nat)
    (rows : List ChildSlots.Event) (empty : rows.filterMap (ChildSlots.project source) = []) :
    (ChildSlots.run nativeKey seals rows).assigned source = 0 := by
  induction rows using List.reverseRecOn with
  | nil => rfl
  | append_singleton prior event ih =>
    rw [List.filterMap_append, List.append_eq_nil_iff] at empty
    simp only [ChildSlots.run, List.foldl_append, List.foldl_cons, List.foldl_nil]
    cases event with
    | other => exact ih empty.1
    | prepare request =>
      change (ChildSlots.prepare nativeKey (ChildSlots.run nativeKey seals prior) request).assigned source = 0
      unfold ChildSlots.prepare
      dsimp only
      split <;> exact ih empty.1
    | choose other record =>
      have diff : other ≠ source := by simpa [ChildSlots.project] using empty.2
      simpa [ChildSlots.run, ChildSlots.step, ChildSlots.allocate, ChildSlots.write, Ne.symm diff]
        using ih empty.1

private theorem assignedAtCut {trace : Journal.Trace} {domain : Request → Prop}
    (valid : Journal.Valid trace domain) (separate : ChildSlots.Separate nativeKey domain)
    {remainder : List Liability}
    (inventory : Journal.InventoryRun trace.cut.inventory.pieces [] trace.entries remainder) :
    (ChildSlots.run nativeKey trace.seals trace.events).assigned trace.source =
      (RecoveryBoundary.beforeFunding (Journal.boundary valid nativeKey inventory)).assigned := by
  cases h : Journal.records trace.entries with
  | nil =>
    rw [noChoiceAssigned _ _ _ ((Journal.global_choices valid).trans h),
      (RecoveryBoundary.at_cutoff (Journal.boundary valid nativeKey inventory)).assigned]
    change 0 = (GrossShare.state (trace.sourceView nativeKey) (Journal.records trace.entries)).assigned
    rw [h]
    rfl
  | cons first rest =>
    have member : first ∈ trace.events.filterMap (ChildSlots.project trace.source) := by
      rw [Journal.global_choices valid, h]
      exact List.mem_cons_self
    obtain ⟨event, found, projection⟩ := List.mem_filterMap.mp member
    cases event with
    | other | prepare => contradiction
    | choose other record =>
      by_cases same : other = trace.source
      · subst other
        exact (Journal.first_funding_frame valid separate inventory ⟨trace.source, record.outcome⟩
          (valid.covered _ found _ rfl) rfl).1
      · simp [ChildSlots.project, same] at projection

/-- The coordinator projection follows the observed calls from deployment.
Failed calls remain in the timed history and contribute their rolled-back event. -/
structure RecoveryHistory (trace : Journal.Trace) (r : FirstFunding.Recovery) where
  calls : List FirstFunding.Attempt
  terminal : FirstFunding.Attempt
  aligned : FirstFunding.JournalPrefix trace
    (FirstFunding.run trace nativeKey FirstFunding.constructed calls).2
  ordered : (calls.map (fun a => a.call.time) ++ [terminal.call.time]).Pairwise (· ≤ ·)
  noEarlier : FirstFunding.NoRecovery trace nativeKey FirstFunding.constructed calls
  call : terminal.call = .recover trace.source r
  commit : FirstFunding.committedRecovery trace (FirstFunding.run trace nativeKey FirstFunding.constructed calls).1 terminal
  atFreeze : (FirstFunding.freeze trace r.time
    (FirstFunding.run trace nativeKey FirstFunding.constructed calls).1).freezeTime = some trace.freezeTime

def RecoveryHistory.before {trace : Journal.Trace} {r : FirstFunding.Recovery}
    (h : RecoveryHistory trace r) : FirstFunding.World :=
  (FirstFunding.run trace nativeKey FirstFunding.constructed h.calls).1

def RecoveryHistory.after {trace : Journal.Trace} {r : FirstFunding.Recovery}
    (h : RecoveryHistory trace r) : FirstFunding.World :=
  (FirstFunding.step trace nativeKey h.before h.terminal).1

private def FrozenReads (trace : Journal.Trace) (w : FirstFunding.World) : Prop :=
  w.frozen = true → w.cash = trace.cut.cash ∧ w.commitment = (GrossShare.snapshot trace.cut.seal).commitment

private theorem freezeReads {trace : Journal.Trace} {w : FirstFunding.World} {time : Nat}
    (reads : FrozenReads trace w) :
    (FirstFunding.freeze trace time w).cash = trace.cut.cash ∧
    (FirstFunding.freeze trace time w).commitment = (GrossShare.snapshot trace.cut.seal).commitment := by
  unfold FirstFunding.freeze
  split
  · exact reads ‹_›
  · exact ⟨rfl, rfl⟩

private theorem readsStep {trace : Journal.Trace} {w : FirstFunding.World} (reads : FrozenReads trace w)
    (a : FirstFunding.Attempt) : FrozenReads trace (FirstFunding.step trace nativeKey w a).1 := by
  rcases a with ⟨call, entered, tail⟩
  cases entered <;> cases tail <;> simp [FirstFunding.step, reads]
  have funded (time : Nat) : FrozenReads trace (FirstFunding.fund trace (FirstFunding.freeze trace time w)) := by
    unfold FirstFunding.fund
    split <;> exact fun _ => freezeReads reads
  cases call <;> simp only [FirstFunding.applyCall, FirstFunding.chooseWorld, FirstFunding.prepareWorld]
  all_goals
    repeat first | exact reads | exact funded _ | exact fun _ => freezeReads reads | split

private theorem readsRun (trace : Journal.Trace) (w : FirstFunding.World) (reads : FrozenReads trace w)
    (calls : List FirstFunding.Attempt) : FrozenReads trace (FirstFunding.run trace nativeKey w calls).1 := by
  induction calls generalizing w with
  | nil => exact reads
  | cons a rest ih => exact ih _ (readsStep reads a)

theorem recoveryOperands {trace : Journal.Trace} {r : FirstFunding.Recovery} (h : RecoveryHistory trace r) :
    let row := FirstFunding.freeze trace r.time h.before
    row.cash = trace.cut.cash ∧ row.commitment = (GrossShare.snapshot trace.cut.seal).commitment ∧
    row.slots = ChildSlots.run nativeKey trace.seals trace.events := by
  have reads := readsRun trace FirstFunding.constructed (by simp [FrozenReads, FirstFunding.constructed,
    FirstFunding.World.frozen]) h.calls
  have slots := FirstFunding.slots_run trace nativeKey FirstFunding.constructed h.calls
  dsimp only at slots
  rw [FirstFunding.journal_prefix_events h.aligned] at slots
  exact ⟨(freezeReads reads).1, (freezeReads reads).2, by
    unfold FirstFunding.freeze
    split <;> exact slots⟩

def sourceState (c : Cut) (entries : List Entry) : Choices.State :=
  GrossShare.state ((c.trace [] entries ⟨0, 0, 0, 0⟩).sourceView nativeKey) (Journal.records entries)

/-- The terminal call consumes the last state of this stream. Its modeled
commit represents the decoded successful recovery tail at that same cut. -/
structure CommittedRun {scope : PendingHistory.Scope} (c : Cut)
    (clearing : PendingHistory.Clearing scope) (prior : List Occurrence)
    (entries : List Entry) (start last : State scope) (r : FirstFunding.Recovery) : Prop where
  cut : AtCut c clearing prior start
  stream : Stream c clearing start entries last
  order : (c.time :: entries.map Entry.time ++ [r.time]).Pairwise (· ≤ ·)

/-- The first recovery read and write are expressed against physical projections.
The branch census and every sum are derived from the committed suffix. -/
theorem firstRecovery {scope : PendingHistory.Scope} {c : Cut}
    {clearing : PendingHistory.Clearing scope} {s last : State scope} {prior : List Occurrence}
    {entries : List Entry} {r : FirstFunding.Recovery}
    (run : CommittedRun c clearing prior entries s last r)
    (history : RecoveryHistory (c.trace prior entries r) r)
    (keys : JournalKeys.check nativeKey (prior ++ slots c entries) = true) :
    let localState := sourceState c entries
    let before := FirstFunding.freeze (c.trace prior entries r) r.time history.before
    let after := history.after
    let k := c.reads.coordinatorK
    let cash := c.reads.coordinatorCash
    let assigned := last.coordinator.assignedCash c.source
    let exported := RecoveryBoundary.exported (Journal.records entries)
    before.funded = false ∧ after.funded = true ∧
    before.cash = cash ∧ before.commitment = k ∧
    before.freezeTime = some c.time ∧ FirstFunding.packed after = FirstFunding.packed before + 256 ∧
    k = exported + weight last.pieces ∧
    localState.children.Nodup ∧
    (∀ child, child ∈ localState.children ↔
      child ∈ (Journal.records entries).map (fun record => nativeKey ⟨c.source, record.outcome⟩)) ∧
    (∀ child, child ∈ localState.children ↔ 0 < localState.chosen child) ∧
    (∀ request, JournalKeys.scope (prior ++ slots c entries) request → request.source = c.source →
      last.coordinator.counters (nativeKey request) = ChildSlots.view localState (nativeKey request)) ∧
    assigned = (localState.children.map (fun child => cash * localState.chosen child / k)).sum ∧
    assigned ≤ cash ∧ after.neutral = cash - assigned ∧
    (0 < k → k * after.neutral = cash * weight last.pieces +
      (localState.children.map (fun child => cash * localState.chosen child % k)).sum) ∧
    (FullAllocation.Covers c.inventory.inventory.pieces (Journal.records entries) → exported = k) ∧
    (exported = k → 0 < localState.children.length → after.neutral ≤ localState.children.length - 1) := by
  obtain ⟨cut, stream, order⟩ := run
  obtain ⟨shape, ok⟩ := FirstFunding.committed_attempt history.commit history.call
  let trace := c.trace prior entries r
  have aligned := slotEvents c prior entries r
  have freeze := FreezeInventory.freeze_inventory c.roots c.cohort c.reads
  obtain ⟨represented, cashRead, kRead, _⟩ := freeze
  obtain ⟨window, foreign, paths⟩ := stream.localReads
  have valid : Journal.Valid trace (JournalKeys.scope (prior ++ slots c entries)) :=
    JournalKeys.journal_valid
      ⟨represented, cut.forkExists, cut.forkBeforeFreeze, order, ok.2.1, window, cut.noSourceRequest,
        foreign, paths, fun _ _ _ _ => trivial⟩ aligned
  have separate := JournalKeys.check_separate keys
  have execution := stream.inventory cut.pendingHistory
    (fun w mem piece => False.elim (cut.preFreezeWins w mem piece))
  rw [cut.emptyChosen, cut.allPieces, cut.emptyDelivered] at execution
  have inventory : Journal.InventoryRun trace.cut.inventory.pieces [] entries last.pieces :=
    ExportInventory.from_freeze c.roots c.cohort c.reads.sealedCash cut.ownerSlots execution
  let boundary := Journal.boundary valid nativeKey inventory
  have align := RecoveryBoundary.at_cutoff boundary
  obtain ⟨physicalCounters, physicalAssigned⟩ := ChoiceWrites.history_refines (stream.writes cut.coordinatorHistory)
  have readAssigned : last.coordinator.assignedCash c.source =
      (RecoveryBoundary.beforeFunding boundary).assigned := by
    rw [physicalAssigned, aligned]
    exact assignedAtCut valid separate inventory
  let localState := sourceState c entries
  have localAssigned : (RecoveryBoundary.beforeFunding boundary).assigned = localState.assigned := align.assigned
  have sameChildren : (RecoveryBoundary.beforeFunding boundary).children = localState.children := align.children
  have cashEq : RecoveryBoundary.cash (trace.sourceView nativeKey) = c.reads.coordinatorCash := by
    simpa [RecoveryBoundary.cash, Journal.Trace.sourceView, ChildSlots.grossSource, Journal.Trace.seals,
      trace, Cut.trace, Journal.Cut.seal, GrossShare.snapshot, Inv11.freeze] using! cashRead.symm
  have kEq : RecoveryBoundary.frozen (trace.sourceView nativeKey) = c.reads.coordinatorK := by
    simpa [RecoveryBoundary.frozen, Journal.Trace.sourceView, ChildSlots.grossSource, Journal.Trace.seals,
      trace, Cut.trace] using! kRead.symm
  have totals : c.reads.coordinatorK = RecoveryBoundary.exported (Journal.records entries) + weight last.pieces := by
    simpa only [kEq] using! Journal.export_totals valid nativeKey inventory
  have keyedPositive : ∀ choice ∈ (Journal.records entries).map (GrossShare.keyed (trace.sourceView nativeKey)),
      0 < choice.commitment := by
    intro choice member
    obtain ⟨record, mem, rfl⟩ := List.mem_map.mp member
    exact (boundary.positiveExports record mem).2
  have fold := Choices.totals_from_initial (RecoveryBoundary.cash (trace.sourceView nativeKey))
    (RecoveryBoundary.frozen (trace.sourceView nativeKey)) _ keyedPositive
  have sum : last.coordinator.assignedCash c.source =
      (localState.children.map (fun child => c.reads.coordinatorCash * localState.chosen child /
        c.reads.coordinatorK)).sum := by
    rw [readAssigned, localAssigned]
    simpa [Inv12.assignedTotal, Inv12.grossCash, cashEq, kEq, List.map_map, Function.comp_def] using
      (show localState.assigned = Inv12.assignedTotal (RecoveryBoundary.cash (trace.sourceView nativeKey))
        (RecoveryBoundary.frozen (trace.sourceView nativeKey)) (localState.children.map localState.chosen)
        from fold.assignedTotal)
  have allocated : RecoveryBoundary.exported (Journal.records entries) ≤
      RecoveryBoundary.frozen (trace.sourceView nativeKey) := by omega
  have bound : last.coordinator.assignedCash c.source ≤ c.reads.coordinatorCash := by
    by_cases positive : 0 < c.reads.coordinatorK
    · simpa only [← readAssigned, cashEq] using
        (RecoveryBoundary.decomposition boundary (kEq ▸ positive) allocated).1
    · suffices noRecords : Journal.records entries = [] by
        rw [readAssigned, localAssigned]
        change (GrossShare.state (trace.sourceView nativeKey) (Journal.records entries)).assigned ≤ _
        rw [noRecords]
        exact Nat.zero_le _
      by_contra nonempty
      suffices h : 0 < RecoveryBoundary.frozen (trace.sourceView nativeKey) by omega
      exact boundary.positiveFrozen nonempty
  have cold : history.before.funded = false :=
    (FirstFunding.firstness trace nativeKey FirstFunding.constructed history.calls).mpr ⟨rfl, history.noEarlier⟩
  have write := FirstFunding.first_write trace nativeKey history.before r ok cold
  have afterEq : history.after = (FirstFunding.step trace nativeKey history.before
      ⟨.recover trace.source r, true, true⟩).1 := by
    unfold RecoveryHistory.after
    rw [shape]
  obtain ⟨rowCash, rowK, rowSlots⟩ := recoveryOperands history
  have actualCash := rowCash.trans cashRead.symm
  have actualK := rowK.trans kRead.symm
  have actualAssigned : FirstFunding.assigned trace (FirstFunding.freeze trace r.time history.before) =
      last.coordinator.assignedCash c.source := by
    change (FirstFunding.freeze trace r.time history.before).slots.assigned c.source = _
    rw [rowSlots, physicalAssigned, aligned]
    rfl
  have beforeCold : (FirstFunding.freeze trace r.time history.before).funded = false := by
    unfold FirstFunding.freeze
    split <;> exact cold
  have funded : history.after.funded = true :=
    congrArg FirstFunding.World.funded (afterEq.trans write.1)
  have neutral : history.after.neutral = c.reads.coordinatorCash - last.coordinator.assignedCash c.source := by
    rw [afterEq, write.1]
    change (FirstFunding.freeze trace r.time history.before).cash -
      FirstFunding.assigned trace (FirstFunding.freeze trace r.time history.before) = _
    rw [actualCash, actualAssigned]
  have writeEq : RecoveryBoundary.initialNeutral boundary = history.after.neutral := by
    rw [RecoveryBoundary.initialNeutral, cashEq, ← readAssigned, neutral]
    rfl
  refine ⟨beforeCold, funded, actualCash, actualK, history.atFreeze, (congrArg FirstFunding.packed afterEq).trans write.2,
    totals, fold.distinct, ?_, fold.support, ?_, sum, bound, neutral, ?_, ?_, ?_⟩
  · rw [← sameChildren]
    exact (Journal.cutoff_keys valid nativeKey inventory).2
  · intro request member source
    rw [physicalCounters, aligned]
    exact (Journal.accounting_frame valid separate request member source).1
  · intro positive
    have result := (RecoveryBoundary.decomposition boundary (kEq ▸ positive) allocated).2
    have residual : RecoveryBoundary.frozen (trace.sourceView nativeKey) -
        RecoveryBoundary.exported (Journal.records entries) = weight last.pieces := by omega
    change _ * RecoveryBoundary.initialNeutral boundary =
      _ * (_ - RecoveryBoundary.exported (Journal.records entries)) +
        (localState.children.map (fun child => _ * localState.chosen child % _)).sum at result
    rw [residual] at result
    simpa only [writeEq, cashEq, kEq] using result
  · intro full
    exact (FullAllocation.full_export_sum (Journal.at_freeze trace nativeKey represented)
      (Journal.inventory_projection inventory) full).trans kEq
  · intro all nonempty
    have dust := (RecoveryBoundary.fully_chosen boundary (all.trans kEq.symm) (sameChildren ▸ nonempty)).2
    simpa only [writeEq, sameChildren] using dust

#print axioms Stream.inventory
#print axioms Stream.writes
#print axioms recoveryOperands
#print axioms firstRecovery

end Inv12.CommittedAllocation
