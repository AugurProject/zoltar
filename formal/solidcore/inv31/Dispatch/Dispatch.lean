import Inv31

namespace Inv31.Dispatch

structure Registration where
  reportId : Nat
  caller : Address
  submitted : Batch
  timestamp : Nat
  settlementTime : Nat

structure Stored where
  reportId : Nat
  sponsor : Address
  batch : Batch

-- The funding and refund path has reached a committed return.
noncomputable def register (r : Registration) : Option Stored := by
  classical
  exact if r.caller ≠ 0 ∧ admitted r.submitted Source.baseCallback r.timestamp r.settlementTime then
    some ⟨r.reportId, r.caller, r.submitted⟩
  else none

theorem registered (r : Registration) (s : Stored) (h : register r = some s) :
    s = ⟨r.reportId, r.caller, r.submitted⟩ ∧ r.caller ≠ 0 ∧
    admitted r.submitted Source.baseCallback r.timestamp r.settlementTime := by
  unfold register at h
  split at h
  · exact ⟨(Option.some.inj h).symm, by assumption⟩
  · contradiction

structure Environment where
  feed : Address
  canonicalFeed : Address
  ledger : Address
  settler : Address
  timestamp : Nat
  entryGas : Nat
  guardGas : Nat → Nat

def context (s : Stored) (e : Environment) : Context :=
  ⟨s.reportId, s.sponsor, e.feed, e.canonicalFeed, e.ledger, e.timestamp, e.entryGas, e.guardGas⟩

structure Frame where
  wrapperSender : Address
  target : Address
  selfSender : Address
  owner : Address
  payload : List UInt8
  callGasOperand : Nat

def frame (e : Environment) (sponsor : Address) (op : Operation) : Frame :=
  ⟨e.feed, e.ledger, e.ledger, sponsor, op.data, op.gasLimit⟩

structure Calls (World : Type) where
  price : World → Nat
  -- The ledger's `_requireInitialized` check in its feed guard.
  initialized : World → Bool
  -- Includes the wrapper's idle and clear-owner requirements.
  blocked : World → Bool
  -- The returned result of the bounded frame, with committed world on success.
  returned : Frame → World → Option World

def ledger (e : Environment) (calls : Calls World) : Ledger World :=
  ⟨calls.price, calls.initialized, calls.blocked, fun owner op gas world =>
    calls.returned { frame e owner op with callGasOperand := gas } world⟩

theorem exact_call (s : Stored) (e : Environment) (calls : Calls World)
    (op : Operation) (w : World) (ready : calls.initialized w = true)
    (linked : e.feed = e.canonicalFeed)
    (clear : calls.blocked w = false) (nonzero : s.sponsor ≠ 0) (allowed : listed op = true) :
    wrapper (context s e) e.feed (ledger e calls) op w =
      calls.returned (frame e s.sponsor op) w :=
  wrapper_uses_funder (context s e) (ledger e calls) op w ready linked clear nonzero allowed

/-- The ledger wrapper rejects an unlisted operation before invoking it, so the feed's
bounded call returns false and the loop keeps the pre-call world. -/
theorem unlisted_call_fails (s : Stored) (e : Environment) (calls : Calls World)
    (op : Operation) (w : World) (unlisted : listed op = false) :
    wrapper (context s e) e.feed (ledger e calls) op w = none :=
  wrapper_requires_listed _ _ _ op w unlisted

-- Between consecutive dispatched slots. All parent-frame work from return
-- through the next GAS sample is included in spent.
structure Remaining (e : Environment) (nextIndex : Nat) where
  afterReturn : Nat
  spent : Nat
  balance : afterReturn = spent + e.guardGas nextIndex

theorem adjacent_after_failure (r : Registration) (s : Stored) (e : Environment)
    (calls : Calls World) (before rest : List Operation) (failed next : Operation)
    (initial current final : World) (prior events : List Attempt)
    (registration : register r = some s)
    (declared : s.batch.operations = before ++ failed :: next :: rest)
    (ready : calls.initialized current = true) (linked : e.feed = e.canonicalFeed)
    (clear : calls.blocked current = false)
    (prefixRun : run (context s e) s.batch (ledger e calls) before 0 initial = some (prior, current))
    (candidate : eligible s.batch e.timestamp (calls.price current) failed = true)
    (firstGas : e.guardGas before.length > gasThreshold failed)
    (returnedFalse : calls.returned (frame e r.caller failed) current = none)
    (nextEligible : eligible s.batch e.timestamp (calls.price current) next = true)
    (remaining : Remaining e (before.length + 1))
    (completed : complete (context s e) s.batch (ledger e calls) e.settler true initial =
      some (events, final)) :
    remaining.afterReturn > remaining.spent + gasThreshold next ∧
    ∃ event later nextWorld,
      step (context s e) s.batch (ledger e calls) (before.length + 1) next current =
        some (event, nextWorld) ∧ event.dispatched = true ∧
      run (context s e) s.batch (ledger e calls) rest (before.length + 1 + 1) nextWorld =
        some (later, final) ∧
      events = prior ++ ⟨r.reportId, r.caller, before.length, true, false⟩ :: event :: later := by
  obtain ⟨rfl, nonzero, _⟩ := registered r s registration
  have failure : wrapper (context ⟨r.reportId, r.caller, r.submitted⟩ e) e.feed (ledger e calls) failed current = none := by
    cases allowed : listed failed
    · exact unlisted_call_fails _ e calls failed current allowed
    · exact (exact_call ⟨r.reportId, r.caller, r.submitted⟩ e calls failed current ready linked clear
        nonzero allowed).trans returnedFalse
  obtain ⟨suffix, suffixRun, allEvents⟩ := completed_failure_preserves_prefix_and_runs_suffix
    _ _ _ _ before (next :: rest) failed _ _ _ _ _ declared completed prefixRun candidate firstGas failure
  have nextGate : eligible r.submitted (context ⟨r.reportId, r.caller, r.submitted⟩ e).now
      ((ledger e calls).price current) next = true := nextEligible
  have nextGas : e.guardGas (before.length + 1) > gasThreshold next := by
    by_cases h : e.guardGas (before.length + 1) > gasThreshold next
    · exact h
    · simp only [run, step, nextGate, ite_true] at suffixRun
      simp [context, h] at suffixRun
  have remainingGas := remaining.balance
  refine ⟨by omega, ?_⟩
  cases hs : step (context ⟨r.reportId, r.caller, r.submitted⟩ e)
      r.submitted (ledger e calls) (before.length + 1) next current with
  | none => simp [run, hs] at suffixRun
  | some pair =>
    obtain ⟨event, nextWorld⟩ := pair
    cases ht : run (context ⟨r.reportId, r.caller, r.submitted⟩ e)
        r.submitted (ledger e calls) rest (before.length + 1 + 1) nextWorld with
    | none => simp [run, hs, ht] at suffixRun
    | some outcome =>
      obtain ⟨later, last⟩ := outcome
      obtain ⟨rfl, rfl⟩ := by simpa [run, hs, ht] using suffixRun
      have dispatched := (dispatch_exact _ _ _ _ _ _ _ _ hs).2.2.2.trans nextGate
      exact ⟨event, later, nextWorld, rfl, dispatched, ht, allEvents⟩

-- Sufficient local dispatch conditions. The next call can itself return false.
theorem next_dispatch (s : Stored) (e : Environment) (calls : Calls World)
    (i : Nat) (op : Operation) (w : World) (remaining : Remaining e i)
    (enough : remaining.afterReturn > remaining.spent + gasThreshold op)
    (gate : eligible s.batch e.timestamp (calls.price w) op = true)
    (ready : calls.initialized w = true) (linked : e.feed = e.canonicalFeed)
    (clear : calls.blocked w = false) (nonzero : s.sponsor ≠ 0) (allowed : listed op = true) :
    let actual := calls.returned (frame e s.sponsor op) w
    step (context s e) s.batch (ledger e calls) i op w =
      some (⟨s.reportId, s.sponsor, i, true, actual.isSome⟩, actual.getD w) := by
  have balance := remaining.balance
  have gas : e.guardGas i > gasThreshold op := by omega
  exact eligible_call_uses_funder _ _ _ _ _ _ gate gas ready linked clear nonzero allowed

-- Applies to any decomposition of the surviving suffix at a later slot.
theorem later_eligible_slot (s : Stored) (e : Environment) (calls : Calls World)
    (earlier later : List Operation) (op : Operation) (start : Nat)
    (initial current final : World) (prior events : List Attempt)
    (prefixRun : run (context s e) s.batch (ledger e calls) earlier start initial =
      some (prior, current))
    (suffixRun : run (context s e) s.batch (ledger e calls) (earlier ++ op :: later) start initial =
      some (events, final))
    (gate : eligible s.batch e.timestamp (calls.price current) op = true)
    (ready : calls.initialized current = true) (linked : e.feed = e.canonicalFeed)
    (clear : calls.blocked current = false) (nonzero : s.sponsor ≠ 0) (allowed : listed op = true) :
    let i := start + earlier.length
    let actual := calls.returned (frame e s.sponsor op) current
    let attempt : Attempt := ⟨s.reportId, s.sponsor, i, true, actual.isSome⟩
    e.guardGas i > gasThreshold op ∧
      ∃ tail, run (context s e) s.batch (ledger e calls) later (i + 1) (actual.getD current) =
        some (tail, final) ∧ events = prior ++ attempt :: tail := by
  dsimp only
  rw [run_append, prefixRun] at suffixRun
  have gas : e.guardGas (start + earlier.length) > gasThreshold op := by
    by_cases h : e.guardGas (start + earlier.length) > gasThreshold op
    · exact h
    · simp [run, step, context, ledger, gate, h, bind, Option.bind] at suffixRun
  refine ⟨gas, ?_⟩
  let actual := calls.returned (frame e s.sponsor op) current
  have dispatch : step (context s e) s.batch (ledger e calls) (start + earlier.length) op current =
      some (⟨s.reportId, s.sponsor, start + earlier.length, true, actual.isSome⟩,
        actual.getD current) :=
    eligible_call_uses_funder _ _ _ _ _ _ gate gas ready linked clear nonzero allowed
  simp only [run, dispatch, bind, Option.bind, pure, Pure.pure] at suffixRun
  cases ht : run (context s e) s.batch (ledger e calls) later (start + earlier.length + 1)
      (actual.getD current) with
  | none => rw [ht] at suffixRun; contradiction
  | some pair =>
    obtain ⟨tail, last⟩ := pair
    rw [ht] at suffixRun
    obtain ⟨rfl, rfl⟩ := by simpa using suffixRun
    exact ⟨tail, rfl, rfl⟩

theorem settled_order_and_authority (r : Registration) (s : Stored) (e : Environment)
    (calls : Calls World) (initial final : World) (events : List Attempt)
    (registration : register r = some s)
    (completed : complete (context s e) s.batch (ledger e calls) e.settler true initial =
      some (events, final))
    (external : e.settler ≠ e.ledger) (notFeed : e.settler ≠ e.canonicalFeed) :
    events.map (fun event => (event.index, event.reportId, event.sponsor)) =
      (List.range r.submitted.operations.length).map (fun i => (i, r.reportId, r.caller)) ∧
    capitalOwner e.ledger e.settler (some r.caller) = e.settler ∧
    (∀ op, wrapper (context s e) e.settler (ledger e calls) op initial = none) ∧
    ∀ other, complete (context s e) s.batch (ledger e calls) other true initial =
      some (events, final) := by
  obtain ⟨rfl, _, admittedBatch⟩ := registered r s registration
  refine ⟨ordered_completion _ _ _ _ _ _ _ admittedBatch.2.2.2.1 completed,
    external_owner _ _ _ external, fun op => wrapper_requires_feed _ _ _ op _ notFeed, ?_⟩
  intro other
  exact (completion_independent_of_settler _ _ _ other e.settler _ _).trans completed

/-- Observed gas consumption from a slot's guard cut to the next cut,
including bounded call, event, and loop work. For a skipped slot a cut
can be placed at the corresponding loop iteration. The last successor
is the terminal parent-frame observation. -/
def withinAllowances (gas : Nat → Nat) (i : Nat) : List Operation → Bool
  | [] => true
  | op :: rest =>
    decide (gas i ≤ gas (i + 1) + (op.gasLimit + Source.overhead)) &&
      withinAllowances gas (i + 1) rest

/-- A single opening reserve covers the strict guard at every remaining
index. This induction constructs the loop result without assuming completed
dispatch, even when a callee returns false or changes the price. -/
theorem funded_suffix (ctx : Context) (batch : Batch) (calls : Ledger World)
    (ops : List Operation) (i margin : Nat) (world : World)
    (reserve : requiredGas ops + margin < ctx.callGas i)
    (caps : ∀ op ∈ ops, (op.gasLimit + 62) / 63 ≤ margin)
    (spent : withinAllowances ctx.callGas i ops = true) :
    ∃ events final, run ctx batch calls ops i world = some (events, final) ∧
      margin < ctx.callGas (i + ops.length) := by
  induction ops generalizing i world with
  | nil => exact ⟨[], world, rfl, by simpa [requiredGas] using reserve⟩
  | cons op rest ih =>
    have cap := caps op (.head _)
    have sum : requiredGas (op :: rest) = op.gasLimit + Source.overhead + requiredGas rest := rfl
    rw [sum] at reserve
    simp only [withinAllowances, Bool.and_eq_true, decide_eq_true_eq] at spent
    have guard : ctx.callGas i > gasThreshold op := by unfold gasThreshold; omega
    obtain ⟨event, next, head⟩ : ∃ event next, step ctx batch calls i op world = some (event, next) := by
      simp only [step, ite_eq_left guard]
      split <;> exact ⟨_, _, rfl⟩
    have remaining : requiredGas rest + margin < ctx.callGas (i + 1) := by
      have := spent.1
      omega
    obtain ⟨events, final, tail, terminal⟩ := ih (i + 1) next remaining
      (fun o ho => caps o (.tail _ ho)) spent.2
    exact ⟨event :: events, final, by simp [run, head, tail],
      by simpa [Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using terminal⟩

theorem dispatch_from_entry (r : Registration) (s : Stored) (e : Environment)
    (calls : Calls World) (world : World) (prelude margin : Nat)
    (registration : register r = some s)
    (entry : s.batch.gasLimit + Source.overhead < e.entryGas)
    (firstCut : e.entryGas ≤ e.guardGas 0 + prelude)
    (slack : prelude + margin ≤ Source.overhead)
    (caps : ∀ op ∈ s.batch.operations, (op.gasLimit + 62) / 63 ≤ margin)
    (spent : withinAllowances e.guardGas 0 s.batch.operations = true) :
    ∃ events final, complete (context s e) s.batch (ledger e calls) e.settler true world =
      some (events, final) ∧ margin < e.guardGas s.batch.operations.length ∧
      events.map (fun event => (event.index, event.reportId, event.sponsor)) =
        (List.range s.batch.operations.length).map (fun i => (i, s.reportId, s.sponsor)) := by
  obtain ⟨rfl, _, admittedBatch⟩ := registered r s registration
  have budget := admittedBatch.2.2.2.2.2.1
  have reserve : requiredGas r.submitted.operations + margin < e.guardGas 0 := by
    dsimp at entry
    omega
  obtain ⟨events, final, ran, terminal⟩ := funded_suffix (context ⟨r.reportId, r.caller, r.submitted⟩ e) r.submitted
    (ledger e calls) r.submitted.operations 0 margin world reserve caps spent
  have nonempty := admittedBatch.2.2.2.1
  have completed : complete (context ⟨r.reportId, r.caller, r.submitted⟩ e) r.submitted (ledger e calls) e.settler true world =
      some (events, final) := by
    simpa [complete, nonempty, context, entry] using ran
  exact ⟨events, final, completed, by simpa [context] using terminal,
    ordered_completion _ _ _ _ _ _ _ nonempty completed⟩

/-- The largest forwarding margin in the registered payload. -/
def forwardingMargin : List Operation → Nat
  | [] => 0
  | op :: rest => max ((op.gasLimit + 62) / 63) (forwardingMargin rest)

private theorem coversMember {ops : List Operation} {op : Operation} (mem : op ∈ ops) :
    (op.gasLimit + 62) / 63 ≤ forwardingMargin ops := by
  induction ops with
  | nil => contradiction
  | cons head tail ih =>
    rcases List.mem_cons.mp mem with rfl | later
    · exact Nat.le_max_left _ _
    · exact Nat.le_trans (ih later) (Nat.le_max_right _ _)

private theorem margin_cost (ops : List Operation) :
    forwardingMargin ops ≤ (requiredGas ops - Source.overhead + 62) / 63 := by
  induction ops with
  | nil => decide
  | cons head tail ih =>
    have sum : requiredGas (head :: tail) =
      head.gasLimit + Source.overhead + requiredGas tail := rfl
    simp only [forwardingMargin, Nat.max_le, sum]
    constructor <;> omega

theorem registered_margin (r : Registration) (s : Stored) (registration : register r = some s) :
    forwardingMargin s.batch.operations ≤ 93651 := by
  obtain ⟨rfl, _, adm⟩ := registered r s registration
  have limit := (current_budget _ _ _ adm).1
  have budget := adm.2.2.2.2.2.1
  have bound := margin_cost r.submitted.operations
  simp only [Source.overhead] at bound
  dsimp
  omega

theorem dispatch_registered (r : Registration) (s : Stored) (e : Environment)
    (calls : Calls World) (world : World) (registration : register r = some s)
    (entry : s.batch.gasLimit + Source.overhead < e.entryGas)
    (prelude : e.entryGas - e.guardGas 0 + forwardingMargin s.batch.operations ≤ Source.overhead)
    (spent : withinAllowances e.guardGas 0 s.batch.operations = true) :
    ∃ events final, complete (context s e) s.batch (ledger e calls) e.settler true world =
      some (events, final) ∧ forwardingMargin s.batch.operations < e.guardGas s.batch.operations.length ∧
      events.map (fun event => (event.index, event.reportId, event.sponsor)) =
        (List.range s.batch.operations.length).map (fun i => (i, s.reportId, s.sponsor)) := by
  exact dispatch_from_entry _ _ _ _ _ _ _ registration entry (by omega) prelude
    (fun _ mem => coversMember mem) spent

/-- For a fixed sequence of parent gas observations, compute the least opening
gas that admits every encountered dispatch. Each successful operation changes
the world used for the next eligibility test. An ordinary failure leaves it intact. -/
def dispatchBudget (ctx : Context) (batch : Batch) (calls : Ledger World)
    (spent : Nat → Nat) : List Operation → Nat → World → Nat
  | [], _, _ => 0
  | op :: rest, i, w =>
    if eligible batch ctx.now (calls.price w) op then
      let next := (wrapper ctx ctx.feed calls op w).getD w
      max (spent i + gasThreshold op + 1) (dispatchBudget ctx batch calls spent rest (i + 1) next)
    else dispatchBudget ctx batch calls spent rest (i + 1) w

/-- This equivalence has no assumed suffix completion or per-iteration spending cap.
The gas observations count cumulative parent consumption from the same opening. -/
theorem exact_dispatch_budget (ctx : Context) (batch : Batch) (calls : Ledger World)
    (opening : Nat) (spent : Nat → Nat)
    (meter : ∀ i, ctx.callGas i = opening - spent i)
    (ops : List Operation) (i : Nat) (w : World) :
    (run ctx batch calls ops i w).isSome = true ↔
      dispatchBudget ctx batch calls spent ops i w ≤ opening := by
  induction ops generalizing i w with
  | nil => simp [run, dispatchBudget]
  | cons op rest ih =>
    by_cases gate : eligible batch ctx.now (calls.price w) op = true
    · simp only [dispatchBudget, gate, ↓reduceIte, Nat.max_le]
      by_cases gas : ctx.callGas i > gasThreshold op
      · have funded : spent i + gasThreshold op + 1 ≤ opening := by
          have := meter i
          omega
        simp only [funded, true_and, run, step, gate, gas, ↓reduceIte, bind, Option.bind]
        specialize ih (i + 1) ((wrapper ctx ctx.feed calls op w).getD w)
        cases returned : run ctx batch calls rest (i + 1) ((wrapper ctx ctx.feed calls op w).getD w) <;>
          simpa [returned] using ih
      · have short : ¬spent i + gasThreshold op + 1 ≤ opening := by
          have := meter i
          omega
        simp [run, step, gate, gas, short]
    · simp only [dispatchBudget, gate, Bool.false_eq_true, ↓reduceIte, run, step, bind, Option.bind]
      specialize ih (i + 1) w
      cases returned : run ctx batch calls rest (i + 1) w <;> simpa [returned] using ih

/-- After an ordinary return of false, the suffix has exactly its own resource
requirement, measured on the restored world at the original later indices. -/
theorem executable_after_failure (ctx : Context) (batch : Batch) (calls : Ledger World)
    (before after : List Operation) (op : Operation) (initial current : World)
    (prior : List Attempt) (opening : Nat) (spent : Nat → Nat)
    (meter : ∀ i, ctx.callGas i = opening - spent i)
    (prefixRun : run ctx batch calls before 0 initial = some (prior, current))
    (gate : eligible batch ctx.now (calls.price current) op = true)
    (gas : ctx.callGas before.length > gasThreshold op)
    (failure : wrapper ctx ctx.feed calls op current = none) :
    (run ctx batch calls (before ++ op :: after) 0 initial).isSome = true ↔
      dispatchBudget ctx batch calls spent after (before.length + 1) current ≤ opening := by
  rw [failure_preserves_prefix_and_runs_suffix ctx batch calls before after op
    initial current prior prefixRun gate gas failure, Option.isSome_map]
  exact exact_dispatch_budget ctx batch calls opening spent meter after _ current

#print axioms executable_after_failure
#print axioms registered_margin
#print axioms dispatch_registered
#print axioms exact_dispatch_budget

#print axioms funded_suffix
#print axioms dispatch_from_entry
#print axioms registered
#print axioms exact_call
#print axioms unlisted_call_fails
#print axioms adjacent_after_failure
#print axioms next_dispatch
#print axioms later_eligible_slot
#print axioms settled_order_and_authority

end Inv31.Dispatch
