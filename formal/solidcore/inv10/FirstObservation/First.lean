import Trace

namespace Inv10.FirstObservation
open TreeClock TreeClock.CohortClock Comparison CommittedClaim

-- These are committed cache writes. The price is the liquidationPrice operand,
-- and the deadline is the priceValidUntil operand, of the lifecycle delegate.
structure Arrival where
  price : Nat
  time : Nat
  validUntil : Nat

def operating (deadline : Nat) : List Arrival → List Quote
  | [] => []
  | a :: rest => ⟨a.price, a.time, deadline⟩ :: operating a.validUntil rest

def importCache (arrivals : List Arrival) : Arrival :=
  arrivals.foldl (fun _ a => a) ⟨0, 0, 0⟩

def activation (cache : Arrival) (time : Nat) : List Quote :=
  if time < cache.validUntil then [⟨cache.price, time, cache.validUntil⟩] else []

def importedQuotes (duringImport : List Arrival) (sealTime : Nat) (later : List Arrival) :
    List Quote :=
  let cache := importCache duringImport
  activation cache sealTime ++ operating cache.validUntil later

-- The two guards route imports and splits into these three roots. A promotion
-- renames a root in the traversal; it does not change the stored batch ID.
inductive Placement where
  | active | current | next
  deriving DecidableEq

def batchId (current next : Nat) : Placement → Nat
  | .active => 0
  | .current => current
  | .next => next

def destinationAfterReplace (place : Placement) (retained commitment : Nat) : Placement :=
  if retained ≠ 0 ∧ commitment ≤ retained then .active else place

def observeRoots (roots : Nat → Option Tree) (current next price epoch : Nat) (batch : Nat) :
    Option Tree :=
  if batch = 0 ∨ (current ≠ 0 ∧ batch = current) ∨ batch = next then
    (roots batch).map (suffix price epoch)
  else roots batch

theorem observed_root (roots : Nat → Option Tree) (current next price epoch : Nat)
    (hasCurrent : current ≠ 0) (place : Placement) :
    observeRoots roots current next price epoch (batchId current next place) =
      (roots (batchId current next place)).map (suffix price epoch) := by
  cases place <;> simp [observeRoots, batchId, hasCurrent]

theorem same_epoch_split_clear (prior : Report) (healthy : Bool) :
    (if healthy then { initialClock prior with mutation := prior.epoch } else initialClock prior) =
      initialClock prior := by
  cases healthy <;> rfl

def birthKey (lastPositionId : Nat) (capital : Capital) (multiplier : Nat) : Key :=
  ⟨maxPrice capital multiplier, lastPositionId + 1⟩

def install (key : Key) (root : Option Tree) : Tree :=
  insert (key, 0) root

theorem installed_row (key : Key) (root : Option Tree) :
    (key, 0) ∈ rows 0 (install key root) :=
  (mem_insert _ _ _).mpr (Or.inl rfl)

theorem split_replacement {key : Key} {root destination : Option Tree}
    {path : List Bool} {taken : Row} {rest : Option Tree}
    (unique : UniqueRows (install key root))
    (detach : remove 0 path (install key root) = some (taken, rest))
    (id : taken.1.id = key.id) :
    taken = (key, 0) ∧ (key, 0) ∈ rows 0 (insert taken destination) := by
  have mem := (mem_remove _ _ _ taken taken _ detach).mpr (Or.inl rfl)
  have read := unique taken (key, 0) mem (installed_row key root) id
  rw [read]
  exact ⟨rfl, installed_row key destination⟩

theorem distinct_leaf_at_birth (fresh : Key) (other : Row) (root : Option Tree)
    (distinct : other.1.id ≠ fresh.id) :
    other ∈ rows 0 (install fresh root) ↔ other ∈ contents root := by
  rw [install, mem_insert]
  have different : other ≠ (fresh, 0) := fun h => distinct (congrArg (fun r : Row => r.1.id) h)
  simp [different]

-- The owner mapping is keyed by the address, while path reads are keyed by ID.
theorem distinct_owner (slots : Nat → Nat) (owner other lastId : Nat)
    (distinct : other ≠ owner) (oldId : slots other ≤ lastId) :
    let written := fun who => if who = owner then lastId + 1 else slots who
    written owner = lastId + 1 ∧ written other = slots other ∧
      written other ≠ written owner := by
  simp [distinct]
  omega

-- Fold the latest applicable healthy epoch, starting with the epoch read by
-- _create. Each list entry is an actual index observation, including a fresh seal.
def cutoff (threshold : Nat) : Nat → Nat → List Quote → Nat
  | _, stamp, [] => stamp
  | epoch, stamp, q :: rest =>
    cutoff threshold (epoch + 1) (if q.price ≤ threshold then epoch + 1 else stamp) rest

def quoteAt (epoch requested : Nat) : List Quote → Option Quote
  | [] => none
  | q :: rest => if requested = epoch + 1 then some q else quoteAt (epoch + 1) requested rest

theorem cutoff_bounds (threshold epoch stamp : Nat) (qs : List Quote) (bounded : stamp ≤ epoch) :
    stamp ≤ cutoff threshold epoch stamp qs ∧ cutoff threshold epoch stamp qs ≤ epoch + qs.length := by
  induction qs generalizing epoch stamp with
  | nil => simpa [cutoff] using bounded
  | cons q qs ih =>
    rw [cutoff, List.length_cons]
    split <;> rename_i condition
    · have h := ih (epoch + 1) (epoch + 1) (Nat.le_refl _)
      omega
    · have h := ih (epoch + 1) stamp (by omega)
      omega

theorem quote_exists (epoch i : Nat) (qs : List Quote)
    (after : epoch < i) (within : i ≤ epoch + qs.length) :
    ∃ q, quoteAt epoch i qs = some q := by
  induction qs generalizing epoch with
  | nil => simp at within; omega
  | cons q qs ih =>
    by_cases first : i = epoch + 1
    · exact ⟨q, by simp [quoteAt, first]⟩
    · simpa [quoteAt, first] using ih (epoch + 1) (by omega) (by simp at within; omega)

theorem quote_before (qs : List Quote) (epoch i : Nat) (before : i ≤ epoch) :
    quoteAt epoch i qs = none := by
  induction qs generalizing epoch with
  | nil => rfl
  | cons q qs ih =>
    simp [quoteAt, show i ≠ epoch + 1 by omega, ih (epoch + 1) (by omega)]

theorem past_cutoff_adverse (threshold epoch stamp i : Nat) (qs : List Quote) (q : Quote)
    (bounded : stamp ≤ epoch) (after : cutoff threshold epoch stamp qs < i)
    (atEpoch : quoteAt epoch i qs = some q) : threshold < q.price := by
  induction qs generalizing epoch stamp with
  | nil => simp [quoteAt] at atEpoch
  | cons a qs ih =>
    by_cases first : i = epoch + 1
    · have eq : a = q := by simpa [quoteAt, first] using atEpoch
      subst q
      apply Nat.lt_of_not_ge
      intro healthy
      simp only [cutoff, ite_eq_left healthy] at after
      have lower := (cutoff_bounds threshold (epoch + 1) (epoch + 1) qs (Nat.le_refl _)).1
      omega
    · simp only [quoteAt, ite_eq_right first] at atEpoch
      simp only [cutoff] at after
      exact ih (epoch + 1) _ (by split <;> omega) after atEpoch

theorem history_operands (threshold : Nat) (qs : List Quote) (prior : Report) (clock : Clock)
    (last : Nat) (bounded : effective clock ≤ prior.epoch) :
    let (r, c, _) := cohortReports threshold qs prior clock last
    r.epoch = prior.epoch + qs.length ∧
    (∀ i, r.time i = (quoteAt prior.epoch i qs).elim (prior.time i) (·.time)) ∧
    effective c = cutoff threshold prior.epoch (effective clock) qs ∧
    c.floor = clock.floor ∧ c.paid = clock.paid := by
  induction qs generalizing prior clock last with
  | nil => simp [cohortReports, cutoff, quoteAt]
  | cons q qs ih =>
    let next := accepted prior q
    let updated := observe next clock threshold
    have ep : next.epoch = prior.epoch + 1 := rfl
    have time (i : Nat) : next.time i = if i = prior.epoch + 1 then q.time else prior.time i := rfl
    have mutation : clock.mutation ≤ next.epoch := by
      have h : clock.mutation ≤ effective clock := Nat.le_max_right _ _
      omega
    have price : next.price = q.price := rfl
    have stamp : effective updated = if q.price ≤ threshold then next.epoch else effective clock := by
      by_cases good : q.price ≤ threshold
      · simpa [updated, good] using healthy_observation_stamps next clock threshold good mutation
      · simp [updated, observe, price, good]
    have newBound : effective updated ≤ next.epoch := by rw [stamp]; split <;> omega
    obtain ⟨len, times, cut, floor, paidEq⟩ := ih next updated q.time newBound
    have fields := observe_fields next clock threshold updated.observed
    have floorEq := congrArg Clock.floor fields
    have paidSame := congrArg Clock.paid fields
    refine ⟨by change (cohortReports threshold qs next updated q.time).1.epoch = _; simp only [List.length_cons]; omega, ?_,
      by simpa only [cohortReports, cutoff, stamp, ep] using cut,
      floor.trans floorEq, paidEq.trans paidSame⟩
    intro i
    change (cohortReports threshold qs next updated q.time).1.time i = _
    rw [times, ep, time, quoteAt]
    by_cases h : i = prior.epoch + 1
    · rw [quote_before qs (prior.epoch + 1) i (by omega)]
      simp [h]
    · simp [h]

theorem read_row {tree : Tree} {carry : Nat} {path : List Bool} {row : Row}
    (read : readPath carry path tree = some row) : row ∈ rows carry tree := by
  induction path generalizing carry tree with
  | nil => cases tree <;> simp_all [readPath, rows]
  | cons dir path ih =>
    cases tree with
    | leaf => simp [readPath] at read
    | branch stamp left right =>
      cases dir
      · exact List.mem_append_left _ (ih (by simpa [readPath] using read))
      · exact List.mem_append_right _ (ih (by simpa [readPath] using read))

theorem row_path {tree : Tree} {carry : Nat} {row : Row}
    (mem : row ∈ rows carry tree) : ∃ path, readPath carry path tree = some row := by
  induction tree generalizing carry with
  | leaf key stamp =>
    simp [rows] at mem
    exact ⟨[], by simp [readPath, mem]⟩
  | branch stamp left right il ir =>
    simp only [rows, List.mem_append] at mem
    rcases mem with h | h
    · obtain ⟨path, read⟩ := il h
      exact ⟨false :: path, read⟩
    · obtain ⟨path, read⟩ := ir h
      exact ⟨true :: path, read⟩

-- _touch and _detach materialize the tracked row's inherited observation tag.
-- The other clock fields are stored on the position or index and survive the move.
structure RetirementRequest (key : Key) (active : Tree) (nextBatch : Nat) where
  path : List Bool
  taken : Row
  remainingActive : Option Tree
  previousNext : Option Tree
  distinctBatch : nextBatch ≠ 0
  uniqueActive : ((rows 0 active).map (fun row => row.1.id)).Nodup
  detach : remove 0 path active = some (taken, remainingActive)
  tracked : taken.1.id = key.id

theorem remove_rows_exact {carry : Nat} {path : List Bool} {tree : Tree}
    {taken : Row} {rest : Option Tree} (detach : remove carry path tree = some (taken, rest)) :
    ∃ pre post, rows carry tree = pre ++ taken :: post ∧ contents rest = pre ++ post := by
  induction path generalizing carry tree rest with
  | nil =>
    cases tree <;> simp [remove] at detach
    obtain ⟨rfl, rfl⟩ := detach
    exact ⟨[], [], rfl, rfl⟩
  | cons dir path ih =>
    cases tree with
    | leaf => simp [remove] at detach
    | branch stamp left right =>
      cases dir
      · cases step : remove (max carry stamp) path left with
        | none => simp [remove, step] at detach
        | some result =>
          obtain ⟨row, kept⟩ := result
          simp [remove, step] at detach
          obtain ⟨rfl, rfl⟩ := detach
          obtain ⟨pre, post, before, after⟩ := ih step
          refine ⟨pre, post ++ rows (max carry stamp) right, ?_, ?_⟩
          · simp [rows, before, List.append_assoc]
          · cases kept <;> simp_all [contents, rows_balance, rows, rows_tagged, List.append_assoc]
      · cases step : remove (max carry stamp) path right with
        | none => simp [remove, step] at detach
        | some result =>
          obtain ⟨row, kept⟩ := result
          simp [remove, step] at detach
          obtain ⟨rfl, rfl⟩ := detach
          obtain ⟨pre, post, before, after⟩ := ih step
          refine ⟨rows (max carry stamp) left ++ pre, post, ?_, ?_⟩
          · simp [rows, before, List.append_assoc]
          · cases kept <;> simp_all [contents, rows_balance, rows, rows_tagged, List.append_assoc]

theorem retirement_move {key : Key} {active : Tree} {nextBatch : Nat} {stamp : Nat}
    (request : RetirementRequest key active nextBatch)
    (mem : (key, stamp) ∈ rows 0 active) :
    request.taken = (key, stamp) ∧
      (∀ row ∈ contents request.remainingActive, row.1.id ≠ key.id) ∧
      (key, stamp) ∈ rows 0 (insert request.taken request.previousNext) := by
  obtain ⟨pre, post, before, after⟩ := remove_rows_exact request.detach
  have unique := request.uniqueActive
  rw [before, List.map_append, List.map_cons] at unique
  have absent : request.taken.1.id ∉ (pre ++ post).map (fun row : Row => row.1.id) := by
    rw [List.nodup_append] at unique
    rw [List.map_append, List.mem_append]
    intro h
    rcases h with h | h
    · exact unique.2.2 _ h _ List.mem_cons_self rfl
    · exact (List.nodup_cons.mp unique.2.1).1 h
  have noActive (row : Row) (survives : row ∈ contents request.remainingActive) :
      row.1.id ≠ key.id := by
    rw [after] at survives
    intro same
    exact absent (List.mem_map.mpr ⟨row, survives, same.trans request.tracked.symm⟩)
  have same := (mem_remove _ _ _ _ _ _ request.detach).mp mem
  have taken : request.taken = (key, stamp) :=
    (same.resolve_right (fun h => noActive _ h rfl)).symm
  exact ⟨taken, noActive, (mem_insert _ _ _).mpr (Or.inl taken.symm)⟩

-- Follow the stored batch ID, including across promotion. An acceptance must
-- visit that batch. A request changes the tracked root without adding a quote.
inductive PositionSteps (key : Key) : Nat → Report → Tree → List Quote → Nat → Report → Tree → Prop where
  | done : PositionSteps key batch report tree [] batch report tree
  | edit : Edit key tree next → PositionSteps key batch report next qs finalBatch final root →
      PositionSteps key batch report tree qs finalBatch final root
  | accept (q : Quote) (current next : Nat) (place : Placement) :
      (place = .current → current ≠ 0) →
      PriceOrdered tree →
      PositionSteps key (batchId current next place) (accepted report q)
        (suffix q.price (accepted report q).epoch tree) qs finalBatch final root →
      PositionSteps key (batchId current next place) report tree (q :: qs) finalBatch final root
  | request (move : RetirementRequest key active nextBatch) :
      PositionSteps key nextBatch report (insert move.taken move.previousNext) qs finalBatch final root →
      PositionSteps key 0 report active qs finalBatch final root

theorem replay_position_rows {key : Key} {batch finalBatch : Nat} {report final : Report}
    {tree root : Tree} {qs : List Quote}
    (steps : PositionSteps key batch report tree qs finalBatch final root) (clock : Clock) (last : Nat)
    (mem : (key, clock.observed) ∈ rows 0 tree) (bounded : clock.observed ≤ report.epoch) :
    let (r, c, _) := cohortReports key.price qs report clock last
    final = r ∧ (key, c.observed) ∈ rows 0 root := by
  induction steps generalizing clock last with
  | done => exact ⟨rfl, mem⟩
  | edit edit _ ih => exact ih clock last (edit_row edit mem) bounded
  | request move _ ih => exact ih clock last (retirement_move move mem).2.2 bounded
  | accept q _ _ _ _ ordered _ ih =>
    have step := replay_rows (Steps.accept q ordered Steps.done) clock last mem bounded
    apply ih (observe (accepted _ q) clock key.price) q.time step.2
    unfold observe recovered
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans bounded (Nat.le_succ _)

def FirstResult (key : Key) (prior final : Report) (qs : List Quote) (row : Row) : Prop :=
  let clock := { initialClock prior with observed := row.2 }
  let cut := cutoff key.price prior.epoch prior.epoch qs
  let obs := adverse final clock row.1.price
  row.1 = key ∧ effective clock = cut ∧ final.epoch = prior.epoch + qs.length ∧
  (obs = 0 ↔ final.price ≤ key.price ∨ cut = final.epoch) ∧
  (obs ≠ 0 → obs = cut + 1 ∧ prior.epoch < obs ∧
    ∃ opening, quoteAt prior.epoch obs qs = some opening ∧ key.price < opening.price ∧
      auctionStart final clock obs = opening.time ∧
      started final clock obs = max opening.time final.restart ∧
      (∀ now, elapsed final clock obs now = now - opening.time) ∧ paid final clock obs = 0)

-- 'prior' is the index report at allocation, not an input position clock.
-- The other inputs are root edits and the parent-chain read at the endpoint.
theorem first_observation {key : Key} {tree root : Tree} {prior final : Report}
    {qs : List Quote} {path : List Bool} {row : Row} {batch finalBatch : Nat} (bornAt : Nat)
    (installed : (key, 0) ∈ rows 0 tree)
    (steps : PositionSteps key batch prior tree qs finalBatch final root)
    (unique : UniqueRows root)
    (read : readPath 0 path root = some row) (id : row.1.id = key.id) :
    FirstResult key prior final qs row := by
  have birth := (new_position prior key.price).1
  have represented := replay_position_rows steps (initialClock prior) bornAt installed (Nat.zero_le _)
  have history := history_operands key.price qs prior (initialClock prior) bornAt (by simp [birth])
  generalize result : cohortReports key.price qs prior (initialClock prior) bornAt = computed
    at represented history
  obtain ⟨_, c, _⟩ := computed
  obtain ⟨rfl, mem⟩ := represented
  obtain ⟨epoch, times, eff, floor, paidEq⟩ := history
  have eq := unique row (key, c.observed) (read_row read) mem id
  subst row
  have fields := cohort_reports_fields key.price qs prior (initialClock prior) bornAt
  rw [result] at fields
  change c = { initialClock prior with observed := c.observed } at fields
  simp only [birth] at eff
  let cut := cutoff key.price prior.epoch prior.epoch qs
  have operands : effective { initialClock prior with observed := c.observed } = cut :=
    fields ▸ eff
  have bounds := cutoff_bounds key.price prior.epoch prior.epoch qs (Nat.le_refl _)
  change prior.epoch ≤ cut ∧ cut ≤ prior.epoch + qs.length at bounds
  dsimp only [FirstResult]
  refine ⟨rfl, operands, epoch, ?_, ?_⟩
  · rw [adverse, operands]
    change (if final.price ≤ key.price ∨ cut = final.epoch then 0 else cut + 1) = 0 ↔
      final.price ≤ key.price ∨ cut = final.epoch
    by_cases h : final.price ≤ key.price ∨ cut = final.epoch
    · simpa only [ite_eq_left h] using (iff_true_intro h).symm
    · simp [h]
  · let obs := adverse final { initialClock prior with observed := c.observed } key.price
    change obs ≠ 0 → obs = cut + 1 ∧ prior.epoch < obs ∧ _
    intro nonzero
    have openingEpoch : obs = cut + 1 := by
      have calculated : obs = if final.price ≤ key.price ∨ cut = final.epoch then 0 else cut + 1 := by
        simp only [obs, adverse, operands]
      rw [calculated] at nonzero ⊢
      split
      · rename_i h
        simp [h] at nonzero
      · rfl
    have before : obs ≤ prior.epoch + qs.length := by
      have distinct : cut ≠ final.epoch := by
        intro equal
        simp [obs, adverse, operands, equal] at nonzero
      omega
    have after : prior.epoch < obs := by omega
    obtain ⟨opening, lookup⟩ := quote_exists prior.epoch obs qs after before
    have bad := past_cutoff_adverse key.price prior.epoch prior.epoch obs qs opening
      (Nat.le_refl _) (by omega) lookup
    have written : final.time obs = opening.time := by simpa [lookup] using times obs
    refine ⟨openingEpoch, after, opening, lookup, bad, ?_, ?_, ?_, ?_⟩
    · change max (final.time obs) 0 = opening.time
      simp [written]
    · change (if obs = 0 then 0 else max (max (final.time obs) 0) final.restart) = _
      simp [nonzero, written]
    · intro now
      change (if obs = 0 then 0 else now - max (final.time obs) 0) = _
      simp [nonzero, written]
    · simp [paid, initialClock]
      exact ite_self 0

theorem first_observation_readback {key : Key} {tree root : Tree} {prior final : Report}
    {qs : List Quote} {batch finalBatch : Nat} (bornAt : Nat)
    (installed : (key, 0) ∈ rows 0 tree)
    (steps : PositionSteps key batch prior tree qs finalBatch final root)
    (unique : UniqueRows root) :
    ∃ path row, readPath 0 path root = some row ∧ FirstResult key prior final qs row := by
  have replay := replay_position_rows steps (initialClock prior) bornAt installed (Nat.zero_le _)
  generalize cohortReports key.price qs prior (initialClock prior) bornAt = computed at replay
  obtain ⟨report, clock, time⟩ := computed
  obtain ⟨path, read⟩ := row_path replay.2
  exact ⟨path, (key, clock.observed), read, first_observation bornAt installed steps unique read rfl⟩

theorem ordinary_creation {prior final : Report} {root : Tree} {finalBatch : Nat} (roots : Nat → Option Tree)
    {path : List Bool} {row : Row} (lastId : Nat) (capital : Capital) (multiplier bornAt deadline : Nat)
    (arrivals : List Arrival)
    (steps : PositionSteps (birthKey lastId capital multiplier) 0 prior
      (install (birthKey lastId capital multiplier) (roots 0)) (operating deadline arrivals) finalBatch final root)
    (unique : UniqueRows root) (read : readPath 0 path root = some row)
    (id : row.1.id = lastId + 1) :
    FirstResult (birthKey lastId capital multiplier) prior final (operating deadline arrivals) row :=
  first_observation bornAt (installed_row _ _) steps unique read id

-- Source split installs a zero-tag receiver. The lifecycle delegate then
-- replaces at the same threshold and may write the same creation epoch again.
def splitDestination (roots : Nat → Option Tree) (rest : Option Tree)
    (current next : Nat) (source : Placement) (retained commitment : Nat) : Option Tree :=
  let target := destinationAfterReplace source retained commitment
  if target = source then rest else roots (batchId current next target)

theorem ordinary_split {prior final : Report} {root : Tree} {rest : Option Tree}
    {path splitPath : List Bool} {row taken : Row} {finalBatch : Nat} (roots : Nat → Option Tree)
    (current next : Nat) (source : Placement) (retained commitment : Nat)
    (key : Key) (bornAt deadline : Nat) (arrivals : List Arrival)
    (allocated : UniqueRows (install key (roots (batchId current next source))))
    (detach : remove 0 splitPath (install key (roots (batchId current next source))) =
      some (taken, rest))
    (receiver : taken.1.id = key.id)
    (steps : PositionSteps key (batchId current next (destinationAfterReplace source retained commitment))
      prior (insert taken (splitDestination roots rest current next source retained commitment))
      (operating deadline arrivals) finalBatch final root)
    (unique : UniqueRows root) (read : readPath 0 path root = some row) (id : row.1.id = key.id) :
    FirstResult key prior final (operating deadline arrivals) row :=
  first_observation bornAt (split_replacement allocated detach receiver).2 steps unique read id

theorem imported_position {key : Key} {tree root : Tree} {final : Report}
    {path : List Bool} {row : Row} {finalBatch : Nat} (place : Placement)
    (duringImport : List Arrival) (sealTime : Nat) (later : List Arrival)
    (installed : Imports key tree)
    (steps : PositionSteps key (batchId 1 2 place) emptyReport tree
      (importedQuotes duringImport sealTime later) finalBatch final root)
    (unique : UniqueRows root) (read : readPath 0 path root = some row) (id : row.1.id = key.id) :
    FirstResult key emptyReport final (importedQuotes duringImport sealTime later) row :=
  first_observation sealTime (import_row installed) steps unique read id

theorem fresh_seal_first (duringImport : List Arrival) (sealTime : Nat) (later : List Arrival)
    (fresh : sealTime < (importCache duringImport).validUntil) :
    let cache := importCache duringImport
    let first : Quote := ⟨cache.price, sealTime, cache.validUntil⟩
    quoteAt 0 1 (importedQuotes duringImport sealTime later) = some first ∧
      accepted emptyReport first = sealReport cache.price sealTime cache.validUntil := by
  simp [importedQuotes, activation, fresh, quoteAt, accepted, acceptOperatingReport,
    sealReport, Nat.not_le.mpr fresh]

theorem expired_seal_first (duringImport : List Arrival) (sealTime : Nat) (later : List Arrival)
    (expired : (importCache duringImport).validUntil ≤ sealTime) :
    quoteAt 0 1 (importedQuotes duringImport sealTime later) =
      later.head?.map (fun a => ⟨a.price, a.time, (importCache duringImport).validUntil⟩) ∧
      sealReport (importCache duringImport).price sealTime (importCache duringImport).validUntil =
        emptyReport := by
  cases later <;> simp [importedQuotes, activation, Nat.not_lt.mpr expired,
    operating, quoteAt, sealReport]

#print axioms observed_root
#print axioms same_epoch_split_clear
#print axioms installed_row
#print axioms split_replacement
#print axioms distinct_leaf_at_birth
#print axioms distinct_owner
#print axioms cutoff_bounds
#print axioms quote_exists
#print axioms quote_before
#print axioms past_cutoff_adverse
#print axioms history_operands
#print axioms read_row
#print axioms row_path
#print axioms remove_rows_exact
#print axioms retirement_move
#print axioms replay_position_rows
#print axioms first_observation
#print axioms first_observation_readback
#print axioms ordinary_creation
#print axioms ordinary_split
#print axioms imported_position
#print axioms fresh_seal_first
#print axioms expired_seal_first

end Inv10.FirstObservation
