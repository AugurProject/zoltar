import Std
import Source

namespace Inv31

abbrev Address := Nat
open Source

structure Operation where
  gasLimit : Nat
  data : List UInt8

structure Batch where
  gasLimit : Nat
  minimumPrice : Nat
  maximumPrice : Nat
  deadline : Nat
  operations : List Operation

def requiredGas (operations : List Operation) : Nat :=
  (operations.map fun op => op.gasLimit + overhead).sum

def admitted (batch : Batch) (baseGas now settlementTime : Nat) : Prop :=
  now + settlementTime ≤ batch.deadline ∧
  batch.minimumPrice ≤ batch.maximumPrice ∧ batch.maximumPrice ≠ 0 ∧
  batch.operations ≠ [] ∧
  (∀ op ∈ batch.operations, 0 < op.gasLimit ∧ op.data.length ≤ maxData) ∧
  requiredGas batch.operations ≤ batch.gasLimit ∧ baseGas + batch.gasLimit ≤ maxCallback

theorem gas_floor (ops : List Operation) (positive : ∀ op ∈ ops, 0 < op.gasLimit) :
    ops.length * (overhead + 1) ≤ requiredGas ops := by
  induction ops with
  | nil => simp [requiredGas]
  | cons op rest ih =>
    have head := positive op (by simp)
    have tail := ih (fun o ho => positive o (by simp [ho]))
    simp only [requiredGas, List.map_cons, List.sum_cons, List.length_cons, Nat.add_mul] at *
    omega

theorem bounded_budget (batch : Batch) (baseGas now settlementTime : Nat)
    (h : admitted batch baseGas now settlementTime) :
    batch.operations.length * (overhead + 1) ≤ batch.gasLimit ∧
    baseGas + batch.gasLimit ≤ maxCallback := by
  obtain ⟨_, _, _, _, operations, budget, callback⟩ := h
  exact ⟨Nat.le_trans (gas_floor _ (fun op mem => (operations op mem).1)) budget, callback⟩

theorem current_budget (batch : Batch) (now settlementTime : Nat)
    (h : admitted batch baseCallback now settlementTime) :
    batch.gasLimit ≤ 6000000 ∧ batch.operations.length ≤ 59 := by
  have bounds := bounded_budget batch baseCallback now settlementTime h
  simp only [baseCallback, maxCallback, overhead] at bounds
  omega

def capitalOwner (ledger sender : Address) (reportOwner : Option Address) : Address :=
  if sender == ledger then reportOwner.getD sender else sender

-- The third-party caller retains its identity even during the self-call.
theorem external_owner (ledger caller : Address) (owner : Option Address)
    (external : caller ≠ ledger) : capitalOwner ledger caller owner = caller := by
  simp [capitalOwner, external]

structure Context where
  reportId : Nat
  funder : Address
  feed : Address
  canonicalFeed : Address
  ledger : Address
  now : Nat
  entryGas : Nat
  callGas : Nat → Nat

-- Option.none represents a revert or exceptional halt in the isolated call.
-- The gas cap is passed through to the operation semantics.
structure Ledger (World : Type) where
  price : World → Nat
  initialized : World → Bool
  entered : World → Bool
  invoke : Address → Operation → Nat → World → Option World

/-- The ledger wrapper admits only listed owner operations: at least four calldata bytes whose
selector is in the compiler-derived allowlist. -/
def listed (op : Operation) : Bool :=
  4 ≤ op.data.length && permitted.contains (op.data.take 4)

def wrapper (ctx : Context) (sender : Address) (ledger : Ledger World)
    (op : Operation) (world : World) : Option World :=
  if ledger.initialized world && sender == ctx.canonicalFeed && !ledger.entered world &&
      ctx.funder != 0 && listed op then
    ledger.invoke (capitalOwner ctx.ledger ctx.ledger (some ctx.funder)) op op.gasLimit world
  else none

theorem wrapper_requires_feed (ctx : Context) (sender : Address) (ledger : Ledger World)
    (op : Operation) (world : World) (unauthorized : sender ≠ ctx.canonicalFeed) :
    wrapper ctx sender ledger op world = none := by
  simp [wrapper, unauthorized]

theorem wrapper_uses_funder (ctx : Context) (ledger : Ledger World) (op : Operation) (world : World)
    (ready : ledger.initialized world = true) (canonical : ctx.feed = ctx.canonicalFeed)
    (idle : ledger.entered world = false) (nonzero : ctx.funder ≠ 0) (allowed : listed op = true) :
    wrapper ctx ctx.feed ledger op world = ledger.invoke ctx.funder op op.gasLimit world := by
  simp [wrapper, ready, canonical, idle, nonzero, allowed, capitalOwner]

theorem wrapper_requires_listed (ctx : Context) (sender : Address) (ledger : Ledger World)
    (op : Operation) (world : World) (unlisted : listed op = false) :
    wrapper ctx sender ledger op world = none := by
  simp [wrapper, unlisted]

/-- The feed's eligibility is the inclusive deadline and canonical price bounds only. The
operation itself is checked by the ledger wrapper after dispatch. -/
def eligible (batch : Batch) (now price : Nat) (_op : Operation) : Bool :=
  now ≤ batch.deadline && batch.minimumPrice ≤ price && price ≤ batch.maximumPrice

def gasThreshold (op : Operation) : Nat :=
  op.gasLimit + (op.gasLimit + 62) / 63 + overhead

structure Attempt where
  reportId : Nat
  sponsor : Address
  index : Nat
  dispatched : Bool
  success : Bool
  deriving DecidableEq, Repr

def step (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (index : Nat) (op : Operation) (world : World) : Option (Attempt × World) :=
  if eligible batch ctx.now (ledger.price world) op then
    if ctx.callGas index > gasThreshold op then
      let result := wrapper ctx ctx.feed ledger op world
      some (⟨ctx.reportId, ctx.funder, index, true, result.isSome⟩, result.getD world)
    else none
  else some (⟨ctx.reportId, ctx.funder, index, false, false⟩, world)

theorem eligible_call_uses_funder (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (index : Nat) (op : Operation) (world : World)
    (gate : eligible batch ctx.now (ledger.price world) op = true)
    (gas : ctx.callGas index > gasThreshold op) (ready : ledger.initialized world = true)
    (canonical : ctx.feed = ctx.canonicalFeed) (idle : ledger.entered world = false)
    (nonzero : ctx.funder ≠ 0) (allowed : listed op = true) :
    let result := ledger.invoke ctx.funder op op.gasLimit world
    step ctx batch ledger index op world =
      some (⟨ctx.reportId, ctx.funder, index, true, result.isSome⟩, result.getD world) := by
  simp [step, gate, gas, wrapper_uses_funder ctx ledger op world ready canonical idle nonzero allowed]

-- Reverting the ledger call discards that call's writes. The enclosing step
-- still emits a failed attempt and returns the pre-call world to the loop.
theorem failed_step (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (index : Nat) (op : Operation) (world : World)
    (gate : eligible batch ctx.now (ledger.price world) op = true)
    (gas : ctx.callGas index > gasThreshold op)
    (failure : wrapper ctx ctx.feed ledger op world = none) :
    step ctx batch ledger index op world =
      some (⟨ctx.reportId, ctx.funder, index, true, false⟩, world) := by
  simp [step, gate, gas, failure]

theorem dispatch_exact (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (index : Nat) (op : Operation) (world next : World) (event : Attempt)
    (h : step ctx batch ledger index op world = some (event, next)) :
    event.index = index ∧ event.reportId = ctx.reportId ∧ event.sponsor = ctx.funder ∧
    event.dispatched = eligible batch ctx.now (ledger.price world) op := by
  unfold step at h
  split at h
  · rename_i eligibleNow
    split at h
    · simp only [Option.some.injEq, Prod.mk.injEq] at h
      rw [← h.1]
      simp [eligibleNow]
    · contradiction
  · rename_i ineligible
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    rw [← h.1]
    simp [ineligible]

def run (ctx : Context) (batch : Batch) (ledger : Ledger World) :
    List Operation → Nat → World → Option (List Attempt × World)
  | [], _, world => some ([], world)
  | op :: rest, index, world => do
    let (event, next) ← step ctx batch ledger index op world
    let (events, final) ← run ctx batch ledger rest (index + 1) next
    return (event :: events, final)

def complete (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (_settler : Address) (selected : Bool) (world : World) : Option (List Attempt × World) :=
  if selected && !batch.operations.isEmpty then
    if ctx.entryGas > batch.gasLimit + overhead then
      run ctx batch ledger batch.operations 0 world
    else none
  else some ([], world)

theorem completion_independent_of_settler (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (a b : Address) (selected : Bool) (world : World) :
    complete ctx batch ledger a selected world = complete ctx batch ledger b selected world := rfl

theorem ordered_attempts (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (ops : List Operation) (index : Nat) (world final : World) (events : List Attempt)
    (h : run ctx batch ledger ops index world = some (events, final)) :
    events.map (fun event => (event.index, event.reportId, event.sponsor)) =
      (List.range' index ops.length).map (fun i => (i, ctx.reportId, ctx.funder)) := by
  induction ops generalizing index world events with
  | nil =>
    simp [run] at h
    simp [← h.1]
  | cons op rest ih =>
    cases hs : step ctx batch ledger index op world with
    | none => simp [run, hs] at h
    | some pair =>
      obtain ⟨event, next⟩ := pair
      cases hr : run ctx batch ledger rest (index + 1) next with
      | none => simp [run, hs, hr] at h
      | some outcome =>
        obtain ⟨tail, last⟩ := outcome
        simp [run, hs, hr] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨idx, report, sponsor, _⟩ := dispatch_exact ctx batch ledger index op world next event hs
        simp [List.range'_succ, idx, report, sponsor, ih _ _ _ hr]

theorem ordered_completion (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (settler : Address) (world final : World) (events : List Attempt)
    (selected : batch.operations ≠ [])
    (h : complete ctx batch ledger settler true world = some (events, final)) :
    events.map (fun event => (event.index, event.reportId, event.sponsor)) =
      (List.range batch.operations.length).map (fun i => (i, ctx.reportId, ctx.funder)) := by
  simp [complete, selected] at h
  simpa [List.range_eq_range'] using ordered_attempts ctx batch ledger batch.operations 0 world final events h.2

theorem run_append (ctx : Context) (batch : Batch) (ledger : Ledger World)
    (prefixOps suffix : List Operation) (index : Nat) (world : World) :
    run ctx batch ledger (prefixOps ++ suffix) index world = (do
      let (before, next) ← run ctx batch ledger prefixOps index world
      let (after, final) ← run ctx batch ledger suffix (index + prefixOps.length) next
      return (before ++ after, final)) := by
  induction prefixOps generalizing index world with
  | nil =>
    simp [run]
    cases run ctx batch ledger suffix index world <;> rfl
  | cons op rest ih =>
    cases hs : step ctx batch ledger index op world with
    | none => simp [run, hs]
    | some pair =>
      obtain ⟨event, next⟩ := pair
      simp only [List.cons_append, run, hs, bind, Option.bind, ih, List.length_cons]
      rw [show index + (rest.length + 1) = index + 1 + rest.length by omega]
      cases hr : run ctx batch ledger rest (index + 1) next with
      | none => rfl
      | some outcome =>
        obtain ⟨events, intermediate⟩ := outcome
        cases htail : run ctx batch ledger suffix (index + 1 + rest.length) intermediate <;>
          simp [pure] <;> rw [htail]

theorem failure_preserves_prefix_and_runs_suffix (ctx : Context) (batch : Batch)
    (ledger : Ledger World) (before after : List Operation) (op : Operation)
    (initial current : World) (prior : List Attempt)
    (prefixRun : run ctx batch ledger before 0 initial = some (prior, current))
    (gate : eligible batch ctx.now (ledger.price current) op = true)
    (gas : ctx.callGas before.length > gasThreshold op)
    (failure : wrapper ctx ctx.feed ledger op current = none) :
    run ctx batch ledger (before ++ op :: after) 0 initial =
      (run ctx batch ledger after (before.length + 1) current).map
        (fun (events, final) =>
          (prior ++ ⟨ctx.reportId, ctx.funder, before.length, true, false⟩ :: events, final)) := by
  rw [run_append, prefixRun]
  simp only [bind, Option.bind, Nat.zero_add, run,
    failed_step ctx batch ledger before.length op current gate gas failure]
  cases htail : run ctx batch ledger after (before.length + 1) current <;>
    simp [pure, Option.map]

theorem completed_failure_preserves_prefix_and_runs_suffix (ctx : Context) (batch : Batch)
    (ledger : Ledger World) (settler : Address) (before after : List Operation) (op : Operation)
    (initial current final : World) (prior events : List Attempt)
    (declared : batch.operations = before ++ op :: after)
    (committed : complete ctx batch ledger settler true initial = some (events, final))
    (prefixRun : run ctx batch ledger before 0 initial = some (prior, current))
    (gate : eligible batch ctx.now (ledger.price current) op = true)
    (gas : ctx.callGas before.length > gasThreshold op)
    (failure : wrapper ctx ctx.feed ledger op current = none) :
    ∃ later, run ctx batch ledger after (before.length + 1) current = some (later, final) ∧
      events = prior ++ ⟨ctx.reportId, ctx.funder, before.length, true, false⟩ :: later := by
  simp [complete, declared] at committed
  have full := committed.2
  rw [failure_preserves_prefix_and_runs_suffix ctx batch ledger before after op
    initial current prior prefixRun gate gas failure] at full
  cases htail : run ctx batch ledger after (before.length + 1) current with
  | none => simp [htail] at full
  | some result =>
    obtain ⟨later, last⟩ := result
    simp [htail] at full
    obtain ⟨rfl, rfl⟩ := full
    exact ⟨later, rfl, rfl⟩

#print axioms bounded_budget
#print axioms current_budget
#print axioms external_owner
#print axioms wrapper_requires_feed
#print axioms wrapper_uses_funder
#print axioms wrapper_requires_listed
#print axioms dispatch_exact
#print axioms completion_independent_of_settler
#print axioms ordered_completion
#print axioms eligible_call_uses_funder
#print axioms completed_failure_preserves_prefix_and_runs_suffix

end Inv31
