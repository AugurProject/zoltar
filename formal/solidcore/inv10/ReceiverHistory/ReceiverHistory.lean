import BirthWrites
import ClaimComparison

namespace Inv10.ReceiverHistory
open TreeClock TreeClock.CohortClock FirstObservation Comparison CommittedClaim

structure Cursor where
  batch : Nat
  report : Report
  root : Tree
  key : Key
  clock : Clock
  writeTime : Nat

def Cursor.row (s : Cursor) : Row := (s.key, s.clock.observed)

def Valid (s : Cursor) : Prop :=
  s.row ∈ rows 0 s.root ∧ effective s.clock ≤ s.report.epoch

def born (batch : Nat) (report : Report) (root : Tree) (key : Key) : Cursor :=
  ⟨batch, report, root, key, initialClock report, report.time report.epoch⟩

theorem birth_valid {s : BirthWrites.Storage} {owner id node batch : Nat} {key : Key}
    {capital : Capital} {report : Report} {root : Tree}
    (birth : BirthWrites.BirthRead s owner id node batch key capital report root) :
    Valid (born batch report root key) := by
  exact ⟨birth.2.2.2.2.2.2.2, by simp [born, initialClock, effective]⟩

theorem seal_valid {key : Key} {root : Tree} (imports : Imports key root)
    (ordered : PriceOrdered root) (batch price time deadline : Nat) :
    Valid ⟨batch, sealReport price time deadline, sealRoot price time deadline root, key,
      observe (sealReport price time deadline) (initialClock emptyReport) key.price, time⟩ := by
  exact ⟨seal_row imports ordered price time deadline, by
    apply Nat.max_le.mpr
    refine ⟨seal_bound price time deadline key.price, ?_⟩
    unfold observe
    split <;> simp [recovered, initialClock, emptyReport]⟩

def observeCursor (s : Cursor) (q : Quote) : Cursor :=
  let report := accepted s.report q
  { s with
    report := report
    writeTime := q.time
    root := suffix q.price report.epoch s.root
    clock := observe report s.clock s.key.price }

-- In the same batch the destination starts at the pruned root. In a move it
-- starts at the other batch's pre-insertion root, including the empty case.
def destination (s : Cursor) (batch : Nat) (pruned other : Option Tree) : Option Tree :=
  if batch = s.batch then pruned else other

def rekey (s : Cursor) (batch price : Nat) (taken : Row) (pruned other : Option Tree) : Cursor :=
  let key : Key := ⟨price, s.key.id⟩
  { s with batch, key, root := insert (key, taken.2) (destination s batch pruned other) }

-- Both detaches have already run. Start at the pruned or other batch
-- root, then apply the source insertion before any receiver insertion.
def transferInsert (row : Row) (price : Nat) (base : Option Tree) : Tree :=
  insert (⟨price, row.1.id⟩, row.2) base

def transferPair (source receiver : Row) (sourcePrice receiverPrice : Nat)
    (base : Option Tree) : Tree :=
  transferInsert receiver receiverPrice (some (transferInsert source sourcePrice base))

def transferReceiver (s : Cursor) (source taken : Row) (pruned other : Option Tree)
    (sourcePrice receiverPrice sourceBatch receiverBatch remainder : Nat) : Cursor :=
  let base := destination s receiverBatch pruned other
  let root := if 0 < remainder ∧ sourceBatch = receiverBatch then
    transferPair source taken sourcePrice receiverPrice base
    else transferInsert taken receiverPrice base
  { s with batch := receiverBatch, key := ⟨receiverPrice, s.key.id⟩, root }

def transferSource (s : Cursor) (taken receiver : Row) (pruned other : Option Tree)
    (sourcePrice receiverPrice sourceBatch receiverBatch : Nat) : Cursor :=
  let base := destination s sourceBatch pruned other
  let root := if sourceBatch = receiverBatch then
    transferPair taken receiver sourcePrice receiverPrice base
    else transferInsert taken sourcePrice base
  { s with batch := sourceBatch, key := ⟨sourcePrice, s.key.id⟩, root }

structure TransferDetach (root : Tree) (source receiver : Row) (pruned : Option Tree) : Prop where
  ordered : ∃ sourcePath receiverPath afterSource,
    remove 0 sourcePath root = some (source, some afterSource) ∧
    remove 0 receiverPath afterSource = some (receiver, pruned)
  distinct : source.1.id ≠ receiver.1.id

-- The second detach reads the first detach's root only when the initial
-- batches coincide. Otherwise each detach leaves its own pruned root.
inductive TransferRoots (source receiver : Cursor) (sourceRow receiverRow : Row) :
    Option Tree → Option Tree → Prop where
  | shared :
      source.batch = receiver.batch → source.root = receiver.root →
      sourcePruned = receiverPruned →
      TransferDetach source.root sourceRow receiverRow sourcePruned →
      TransferRoots source receiver sourceRow receiverRow sourcePruned receiverPruned
  | separate :
      source.batch ≠ receiver.batch →
      remove 0 sourcePath source.root = some (sourceRow, sourcePruned) →
      remove 0 receiverPath receiver.root = some (receiverRow, receiverPruned) →
      TransferRoots source receiver sourceRow receiverRow sourcePruned receiverPruned

structure Transfer (source receiver : Cursor) where
  sourceRow : Row
  receiverRow : Row
  sourcePruned : Option Tree
  receiverPruned : Option Tree
  sourcePrice : Nat
  receiverPrice : Nat
  activeRoot : Option Tree
  sourceCommitment : Nat
  receiverBefore : Nat
  transferred : Nat
  sourceTarget : Nat
  receiverTarget : Nat
  minimum : Nat
  positive : 0 < transferred
  available : transferred ≤ sourceCommitment
  cohort : receiver.batch = 0 ∨ source.batch = receiver.batch
  distinct : sourceRow.1.id ≠ receiverRow.1.id
  sourceId : sourceRow.1.id = source.key.id
  receiverId : receiverRow.1.id = receiver.key.id
  receiverLive : 0 < receiverBefore
  sameReport : source.report = receiver.report
  roots : TransferRoots source receiver sourceRow receiverRow sourcePruned receiverPruned

def Transfer.remainder {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  w.sourceCommitment - w.transferred

def Transfer.sourceRetained {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  min w.sourceTarget w.remainder

def Transfer.receiverCommitment {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  w.receiverBefore + w.transferred

def Transfer.receiverRetained {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  let residual := w.sourceTarget - w.remainder
  if receiver.batch ≠ 0 ∧ w.minimum ≤ w.receiverTarget + residual then
    w.receiverTarget + residual
  else w.receiverTarget

def Transfer.sourceBatch {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  BirthWrites.reinsertBatch source.batch w.sourceRetained w.remainder

def Transfer.receiverBatch {source receiver : Cursor} (w : Transfer source receiver) : Nat :=
  BirthWrites.reinsertBatch receiver.batch w.receiverRetained w.receiverCommitment

def Transfer.sourcePost {source receiver : Cursor} (w : Transfer source receiver) : Cursor :=
  transferSource source w.sourceRow w.receiverRow w.sourcePruned
    (if source.batch = receiver.batch then w.activeRoot else w.receiverPruned)
    w.sourcePrice w.receiverPrice w.sourceBatch w.receiverBatch

def Transfer.receiverPost {source receiver : Cursor} (w : Transfer source receiver) : Cursor :=
  transferReceiver receiver w.sourceRow w.receiverRow w.receiverPruned
    (if source.batch = receiver.batch then w.activeRoot else w.sourcePruned)
    w.sourcePrice w.receiverPrice w.sourceBatch w.receiverBatch w.remainder

theorem transfer_reports {source receiver : Cursor} (w : Transfer source receiver) :
    w.sourcePost.report = source.report ∧ w.receiverPost.report = source.report :=
  ⟨rfl, w.sameReport.symm⟩

theorem mismatched_reports {source receiver : Cursor} (different : source.report ≠ receiver.report) :
    ¬ Nonempty (Transfer source receiver) :=
  fun ⟨w⟩ => different w.sameReport

theorem transfer_rows {source receiver : Cursor} (w : Transfer source receiver) :
    w.sourceRow ∈ rows 0 source.root ∧ w.receiverRow ∈ rows 0 receiver.root := by
  cases w.roots with
  | shared _ root _ detaches =>
    obtain ⟨_, _, _, first, second⟩ := detaches.ordered
    exact ⟨(mem_remove _ _ _ _ _ _ first).mpr (Or.inl rfl),
      root ▸ (mem_remove _ _ _ _ _ _ first).mpr
        (Or.inr ((mem_remove _ _ _ _ _ _ second).mpr (Or.inl rfl)))⟩
  | separate _ first second =>
    exact ⟨(mem_remove _ _ _ _ _ _ first).mpr (Or.inl rfl),
      (mem_remove _ _ _ _ _ _ second).mpr (Or.inl rfl)⟩

theorem transfer_distinct_batches {source receiver : Cursor} (w : Transfer source receiver)
    (distinct : source.batch ≠ receiver.batch) (live : 0 < w.remainder) :
    receiver.batch = 0 ∧ w.receiverPost.batch = 0 ∧
    ((w.sourceRetained ≠ 0 ∧ w.remainder ≤ w.sourceRetained) ∧
      w.sourcePost.batch = 0 ∧
      w.sourcePost.root = transferPair w.sourceRow w.receiverRow w.sourcePrice w.receiverPrice w.receiverPruned ∧
      w.receiverPost.root = w.sourcePost.root ∨
    ¬ (w.sourceRetained ≠ 0 ∧ w.remainder ≤ w.sourceRetained) ∧
      w.sourcePost.batch = source.batch ∧
      w.sourcePost.root = transferInsert w.sourceRow w.sourcePrice w.sourcePruned ∧
      w.receiverPost.root = transferInsert w.receiverRow w.receiverPrice w.receiverPruned) := by
  have active := w.cohort.resolve_right distinct
  have queued : source.batch ≠ 0 := fun zero => distinct (zero.trans active.symm)
  have receiverBatch : w.receiverBatch = 0 := by
    simp [Transfer.receiverBatch, BirthWrites.reinsertBatch, active]
  refine ⟨active, receiverBatch, ?_⟩
  by_cases moves : w.sourceRetained ≠ 0 ∧ w.remainder ≤ w.sourceRetained
  · have sourceBatch : w.sourceBatch = 0 := by
      simp [Transfer.sourceBatch, BirthWrites.reinsertBatch, moves]
    exact Or.inl ⟨moves, sourceBatch, by
      simp [Transfer.sourcePost, transferSource, sourceBatch, receiverBatch, destination, Ne.symm queued, distinct],
      by simp [Transfer.receiverPost, Transfer.sourcePost, transferReceiver, transferSource,
        sourceBatch, receiverBatch, destination, queued, Ne.symm queued, active, live]⟩
  · have sourceBatch : w.sourceBatch = source.batch := by
      simp [Transfer.sourceBatch, BirthWrites.reinsertBatch, moves]
    exact Or.inr ⟨moves, sourceBatch, by
      simp [Transfer.sourcePost, transferSource, sourceBatch, receiverBatch, destination, queued],
      by simp [Transfer.receiverPost, transferReceiver, sourceBatch, receiverBatch, destination,
        queued, active]⟩

def merge (s : Cursor) (ctx : Context) (leaf : Leaf) (batch price : Nat)
    (taken : Row) (pruned other : Option Tree) : Cursor :=
  let (root, clock) := finishMerge ctx s.key.id leaf taken.2 price (destination s batch pruned other)
  { s with batch, key := ⟨price, s.key.id⟩, root, clock, writeTime := ctx.now }

-- A selected live position keeps its ID. Steps that remove it permanently
-- terminate this history. A new live ID starts from a separate birth.
inductive Step : Cursor → Cursor → Prop where
  | frame : Edit s.key s.root root → Step s { s with root }
  | accept (q : Quote) (current next : Nat) (place : Placement) :
      s.batch = batchId current next place →
      (place = .current → current ≠ 0) →
      PriceOrdered s.root → s.writeTime ≤ q.time → Step s (observeCursor s q)
  | request (move : RetirementRequest s.key s.root next) :
      s.batch = 0 →
      Step s { s with batch := next, root := insert move.taken move.previousNext }
  | replace :
      UniqueRows s.root →
      remove 0 path s.root = some (taken, pruned) →
      taken.1.id = s.key.id →
      0 < commitment →
      Step s (rekey s (BirthWrites.reinsertBatch s.batch retained commitment) price taken pruned other)
  | transferReceiver (w : Transfer source s) :
      UniqueRows s.root → Step s w.receiverPost
  | transferSource (w : Transfer s receiver) :
      UniqueRows s.root → 0 < w.remainder → Step s w.sourcePost
  | restart (time : Nat) : Step s { s with report := { s.report with restart := time } }
  | penalty (before : Cursor) (obs reward : Nat) :
      before.key.id = s.key.id → before.report = s.report →
      obs = adverse before.report before.clock before.key.price →
      obs ≠ 0 →
      Step s { s with clock := { s.clock with
        penaltyTime := s.report.time obs
        paid := paid before.report before.clock obs + reward } }
  | clear : Step s { s with clock := { s.clock with mutation := s.report.epoch } }
  | credit (ctx : Context) (bidId caller : Nat) (leaf : Leaf) :
      s.writeTime ≤ ctx.now →
      ctx.report = s.report →
      settle (ctx.owners (ctx.auction.bids bidId).bidder) = some leaf →
      leaf.clock = s.clock →
      (receiverRow ctx bidId leaf).1 = s.key →
      UniqueRows s.root →
      remove 0 path s.root = some (taken, pruned) →
      taken.1.id = s.key.id →
      Step s (merge s ctx leaf
        (BirthWrites.reinsertBatch s.batch (if s.batch = 0 then retained else retained + (runClaim ctx bidId caller).share.commitment)
          (runClaim ctx bidId caller).receiver.capital.commitment)
        (runClaim ctx bidId caller).receiver.threshold taken pruned other)

theorem detach_selected {s : Cursor} {path : List Bool} {taken : Row} {pruned : Option Tree}
    (valid : Valid s) (unique : UniqueRows s.root)
    (detach : remove 0 path s.root = some (taken, pruned)) (id : taken.1.id = s.key.id) :
    taken = s.row :=
  unique taken s.row ((mem_remove _ _ _ _ _ _ detach).mpr (Or.inl rfl)) valid.1 id

theorem merge_bound (ctx : Context) (clock : Clock) (price : Nat)
    (bounded : effective clock ≤ ctx.report.epoch) :
    effective (sourceMergeClock ctx clock price) ≤ ctx.report.epoch := by
  by_cases fresh : ctx.cachedPrice ≤ price ∧ ctx.now < ctx.validUntil <;>
    by_cases turn : effective clock = ctx.report.epoch ∧ price < ctx.report.price <;>
    simp only [sourceMergeClock, fresh, turn, true_and, ↓reduceIte] <;>
    simp only [effective, Nat.max_le] at bounded ⊢ <;> omega

theorem step_valid {s t : Cursor} (step : Step s t) (valid : Valid s) : Valid t := by
  cases step with
  | frame edit => exact ⟨edit_row edit valid.1, valid.2⟩
  | accept q _ _ _ _ _ ordered _ =>
    have obs := Nat.le_trans (Nat.le_max_left _ _) valid.2
    have mutation := Nat.le_trans (Nat.le_max_right _ _) valid.2
    have stamp := suffix_row (price := q.price) (epoch := (accepted s.report q).epoch)
      ordered valid.1 (Nat.le_trans obs (Nat.le_succ _))
    refine ⟨?_, ?_⟩
    · by_cases healthy : q.price ≤ s.key.price <;>
        simpa [Cursor.row, observeCursor, observe, recovered, accepted, acceptOperatingReport,
          record, healthy] using stamp
    · by_cases healthy : q.price ≤ s.key.price <;>
        simp [observeCursor, observe, recovered, effective, accepted, acceptOperatingReport,
          record, healthy, Nat.max_le] <;> omega
  | request move _ => exact ⟨(retirement_move move valid.1).2.2, valid.2⟩
  | replace unique detach id _ =>
    rw [detach_selected valid unique detach id]
    exact ⟨(mem_insert _ _ _).mpr (Or.inl rfl), valid.2⟩
  | transferReceiver w unique =>
    have selected := unique _ _ (transfer_rows w).2 valid.1 w.receiverId
    refine ⟨?_, valid.2⟩
    simp only [Transfer.receiverPost, transferReceiver, Cursor.row, transferPair, transferInsert]
    rw [selected]
    split <;> exact (mem_insert _ _ _).mpr (Or.inl rfl)
  | transferSource w unique _ =>
    have selected := unique _ _ (transfer_rows w).1 valid.1 w.sourceId
    refine ⟨?_, valid.2⟩
    simp only [Transfer.sourcePost, transferSource, Cursor.row, transferPair, transferInsert]
    rw [selected]
    split
    · exact (mem_insert _ _ _).mpr (Or.inr ((mem_insert _ _ _).mpr (Or.inl rfl)))
    · exact (mem_insert _ _ _).mpr (Or.inl rfl)
  | restart => exact valid
  | penalty => exact valid
  | clear =>
    exact ⟨valid.1, Nat.max_le.mpr ⟨Nat.le_trans (Nat.le_max_left _ _) valid.2, Nat.le_refl _⟩⟩
  | credit ctx bidId caller leaf _ report live clock key unique detach id =>
    rename_i taken pruned retained other _
    have selected := detach_selected valid unique detach id
    let claim := runClaim ctx bidId caller
    let kept := if s.batch = 0 then retained else retained + claim.share.commitment
    let batch := BirthWrites.reinsertBatch s.batch kept claim.receiver.capital.commitment
    have mergeId : claim.id = (receiverRow ctx bidId leaf).1.id :=
      (merge_frame ctx bidId caller live).1
    have receiverId : (receiverRow ctx bidId leaf).1.id = s.key.id := congrArg Key.id key
    rw [selected]
    refine ⟨?_, ?_⟩
    · let base := destination s batch pruned other
      have ⟨mem, finalClock, _⟩ := committed_reinsertion (caller := caller) live base
      change (⟨claim.receiver.threshold, claim.id⟩, claim.receiver.clock.observed) ∈ rows 0 _ at mem
      rw [mergeId] at mem
      change (⟨claim.receiver.threshold, s.key.id⟩,
        (finishMerge ctx s.key.id leaf s.clock.observed claim.receiver.threshold base).2.observed) ∈
        rows 0 (finishMerge ctx s.key.id leaf s.clock.observed claim.receiver.threshold base).1
      rw [← receiverId, ← clock]
      rw [← finalClock] at mem
      exact mem
    · change effective (sourceMergeClock ctx { leaf.clock with observed := s.clock.observed } _) ≤ s.report.epoch
      rw [clock, ← report]
      exact merge_bound _ _ _ (report ▸ valid.2)

inductive History : Cursor → Cursor → Prop where
  | start : History s s
  | write : History s t → Step t u → History s u

theorem replay {s t : Cursor} (history : History s t) (valid : Valid s) : Valid t := by
  induction history with
  | start => exact valid
  | write _ step ih => exact step_valid step ih

theorem history_id {s t : Cursor} (history : History s t) : t.key.id = s.key.id := by
  induction history with
  | start => rfl
  | write _ step ih =>
    cases step <;> exact ih

theorem selected_epoch {s t : Cursor} (history : History s t) (valid : Valid s)
    (unique : UniqueRows t.root) {path : List Bool} {row : Row}
    (read : readPath 0 path t.root = some row) (id : row.1.id = t.key.id) :
    row.1 = t.key ∧ max row.2 t.clock.mutation = effective t.clock ∧
      effective t.clock ≤ t.report.epoch := by
  have reached := replay history valid
  have same := unique row t.row (read_row read) reached.1 id
  subst row
  exact ⟨rfl, rfl, reached.2⟩

theorem latest_after_healthy {s : Cursor} {q : Quote}
    (healthy : q.price ≤ s.key.price) (bounded : effective s.clock ≤ s.report.epoch) :
    effective (observeCursor s q).clock = (observeCursor s q).report.epoch := by
  have mutation := Nat.le_trans (Nat.le_max_right _ _) bounded
  simp [observeCursor, observe, recovered, healthy, effective, accepted, acceptOperatingReport,
    record, Nat.max_eq_left (Nat.le_succ_of_le mutation)]

-- A fresh distress merge can lower the effective stamp to the report's
-- predecessor. Any report strictly past the cutoff has a predecessor at
-- or above it, including a merge in the recovery report itself.
theorem step_after_cutoff {s t : Cursor} {cutoff : Nat}
    (step : Step s t) (valid : Valid s) (later : cutoff < s.report.epoch)
    (stamped : cutoff ≤ effective s.clock) :
    cutoff < t.report.epoch ∧ cutoff ≤ effective t.clock := by
  cases step with
  | accept q _ _ _ _ _ _ _ =>
    refine ⟨Nat.lt_trans later (Nat.lt_succ_self _), ?_⟩
    by_cases healthy : q.price ≤ s.key.price
    · have bound : cutoff ≤ max (s.report.epoch + 1) s.clock.mutation :=
        Nat.le_trans (Nat.le_of_lt (Nat.lt_trans later (Nat.lt_succ_self _))) (Nat.le_max_left _ _)
      simpa [observeCursor, observe, recovered, healthy, accepted, acceptOperatingReport, record,
        effective] using bound
    · simpa [observeCursor, observe, accepted, acceptOperatingReport, record, healthy] using stamped
  | clear => exact ⟨later, Nat.le_trans (Nat.le_of_lt later) (Nat.le_max_right _ _)⟩
  | credit ctx bidId caller leaf _ report _ clock _ unique detach id =>
    refine ⟨later, ?_⟩
    rw [detach_selected valid unique detach id]
    simp only [merge, finishMerge, Cursor.row, clock]
    rw [show { s.clock with observed := s.clock.observed } = s.clock from by cases s.clock; rfl]
    rw [← report] at later
    unfold sourceMergeClock
    dsimp only
    split <;> split <;> rename_i _ turn <;>
      simp only [effective, Nat.max_self] at stamped turn ⊢ <;> omega
  | frame | request | replace | transferReceiver | transferSource | restart | penalty =>
    exact ⟨later, stamped⟩

theorem history_after_cutoff {s t : Cursor} {cutoff : Nat}
    (history : History s t) (valid : Valid s) (later : cutoff < s.report.epoch)
    (stamped : cutoff ≤ effective s.clock) :
    cutoff < t.report.epoch ∧ cutoff ≤ effective t.clock := by
  induction history with
  | start => exact ⟨later, stamped⟩
  | write earlier step ih =>
    exact step_after_cutoff step (replay earlier valid) ih.1 ih.2

theorem history_report_epoch {s t : Cursor} (history : History s t) :
    s.report.epoch ≤ t.report.epoch := by
  induction history with
  | start => exact Nat.le_refl _
  | write _ step ih =>
    cases step with
    | accept => exact Nat.le_trans ih (Nat.le_succ _)
    | frame | request | replace | transferReceiver | transferSource |
      restart | penalty | clear | credit => exact ih

-- Only accepted reports and repair credits can write either input of
-- auctionStart. Display-only restarts do not affect these bounds.
def Timed (s : Cursor) : Prop :=
  (∀ a b, a ≤ b → b ≤ s.report.epoch → s.report.time a ≤ s.report.time b) ∧
  s.report.time s.report.epoch ≤ s.writeTime ∧ s.clock.floor ≤ s.writeTime

theorem step_timed {s t : Cursor} (step : Step s t) (valid : Valid s) (timed : Timed s) :
    Timed t := by
  cases step with
  | accept q _ _ _ _ _ _ ordered =>
    obtain ⟨mono, latest, floor⟩ := timed
    have toQuote := Nat.le_trans latest ordered
    refine ⟨?_, ?_, ?_⟩
    · intro a b ab bound
      change b ≤ s.report.epoch + 1 at bound
      change (if a = s.report.epoch + 1 then q.time else s.report.time a) ≤
        (if b = s.report.epoch + 1 then q.time else s.report.time b)
      split <;> split <;> rename_i ha hb
      · exact Nat.le_refl _
      · omega
      · exact Nat.le_trans (mono a s.report.epoch (by omega) (Nat.le_refl _)) toQuote
      · exact mono a b ab (by omega)
    · simp [observeCursor, accepted, acceptOperatingReport, record]
    · have bounded := Nat.le_trans floor ordered
      simp only [observeCursor, observe]
      split <;> exact bounded
  | credit ctx _ _ leaf ordered report _ clock _ unique detach id =>
    rw [detach_selected valid unique detach id]
    refine ⟨timed.1, Nat.le_trans timed.2.1 ordered, ?_⟩
    simp only [merge, finishMerge, Cursor.row, clock]
    unfold sourceMergeClock
    dsimp only
    split <;> split <;> first | exact Nat.le_refl _ | exact Nat.le_trans timed.2.2 ordered
  | frame | request | replace | transferReceiver | transferSource | restart | penalty | clear =>
    exact timed

theorem history_timed {s t : Cursor} (history : History s t) (valid : Valid s) (timed : Timed s) :
    Timed t := by
  induction history with
  | start => exact timed
  | write earlier step ih => exact step_timed step (replay earlier valid) ih

theorem history_write_time {s t : Cursor} (history : History s t) :
    s.writeTime ≤ t.writeTime := by
  induction history with
  | start => exact Nat.le_refl _
  | write _ step ih =>
    cases step with
    | accept _ _ _ _ _ _ _ ordered => exact Nat.le_trans ih ordered
    | credit _ _ _ _ ordered => exact Nat.le_trans ih ordered
    | frame | request | replace | transferReceiver | transferSource | restart | penalty | clear =>
      exact ih

theorem history_keeps_time {s t : Cursor} (history : History s t)
    {epoch : Nat} (bounded : epoch ≤ s.report.epoch) :
    t.report.time epoch = s.report.time epoch := by
  induction history with
  | start => rfl
  | write earlier step ih =>
    have past := Nat.le_trans bounded (history_report_epoch earlier)
    cases step with
    | accept =>
      have old := Nat.ne_of_lt (Nat.lt_succ_of_le past)
      simpa [observeCursor, accepted, acceptOperatingReport, record, old] using ih
    | frame | request | replace | transferReceiver | transferSource | restart | penalty | clear | credit =>
      exact ih

theorem adverse_at_or_before {s : Cursor} (valid : Valid s) :
    adverse s.report s.clock s.key.price ≤ s.report.epoch := by
  have bound := valid.2
  unfold adverse
  split <;> omega

-- Raw leaf and ancestor tags, in root-to-leaf order.
def rawPath : List Bool → Tree → Option (Key × Nat × List Nat)
  | [], .leaf key raw => some (key, raw, [])
  | false :: tail, .branch stamp left _ =>
      (rawPath tail left).map (fun (key, raw, tags) => (key, raw, stamp :: tags))
  | true :: tail, .branch stamp _ right =>
      (rawPath tail right).map (fun (key, raw, tags) => (key, raw, stamp :: tags))
  | _, _ => none

-- A third leaf survives both detaches and lies between the new prices.
-- Inserting the receiver first shortens its path from [true, true] to [true].
theorem transfer_same_batch_fixture :
    let source : Key := ⟨10, 1⟩
    let receiver : Key := ⟨20, 2⟩
    let survivor : Key := ⟨18, 3⟩
    let report := record (record (record emptyReport 1 1) 2 2) 3 3
    let root := Tree.branch 3 (.leaf source 1) (.branch 0 (.leaf survivor 0) (.leaf receiver 2))
    let clock : Clock := ⟨3, 0, 0, 0, 0⟩
    let before : Cursor := ⟨0, report, root, receiver, clock, 3⟩
    let beforeSource := { before with key := source }
    let pruned := some (Tree.leaf survivor 3)
    let after := transferReceiver before (source, 3) (receiver, 3) pruned none 12 25 0 0 4
    let afterSource := transferSource beforeSource (source, 3) (receiver, 3) pruned none 12 25 0 0
    Step before after ∧ Step beforeSource afterSource ∧ Valid after ∧ Valid afterSource ∧
      after.root = .branch 0 (.leaf ⟨12, 1⟩ 3) (.branch 0 (.leaf survivor 3) (.leaf ⟨25, 2⟩ 3)) ∧
      afterSource.root = after.root ∧
      rawPath [true, true] after.root = some (⟨25, 2⟩, 3, [0, 0]) ∧
      readPath 0 [true, true] after.root = some after.row ∧
      readPath 0 [false] afterSource.root = some afterSource.row := by
  intro source receiver survivor report root clock before beforeSource pruned after afterSource
  have unique : UniqueRows root := by
    intro a b ha hb same
    simp [root, rows] at ha hb
    rcases ha with rfl | rfl | rfl <;> rcases hb with rfl | rfl | rfl <;>
      first | rfl | simp [source, receiver, survivor] at same
  have detaches : TransferDetach root (source, 3) (receiver, 3) pruned :=
    ⟨⟨[false], [true], _, rfl, rfl⟩, by decide⟩
  let w : Transfer beforeSource before :=
    ⟨(source, 3), (receiver, 3), pruned, pruned, 12, 25, none, 5, 6, 1, 0, 0, 0,
      by decide, by decide, Or.inl rfl, by decide, rfl, rfl, by decide, rfl, .shared rfl rfl rfl detaches⟩
  have step : Step before after := .transferReceiver w unique
  have sourceStep : Step beforeSource afterSource := .transferSource w unique (by change 0 < 4; decide)
  have valid : Valid before := by
    simp [Valid, before, Cursor.row, root, clock, rows, effective, report, record]
  have sourceValid : Valid beforeSource := by
    simp [Valid, beforeSource, before, Cursor.row, root, clock, rows, effective, report, record]
  have shape : after.root =
      .branch 0 (.leaf ⟨12, 1⟩ 3) (.branch 0 (.leaf survivor 3) (.leaf ⟨25, 2⟩ 3)) := rfl
  have receiverPath : rawPath [true, true] after.root = some (⟨25, 2⟩, 3, [0, 0]) := rfl
  have receiverRead : readPath 0 [true, true] after.root = some after.row := rfl
  have sourceRead : readPath 0 [false] afterSource.root = some afterSource.row := rfl
  exact ⟨step, sourceStep, step_valid step valid, step_valid sourceStep sourceValid,
    shape, rfl, receiverPath, receiverRead, sourceRead⟩

-- Both roots have survivors. The active survivor falls between the new
-- thresholds, so the resulting paths check the source-first insert order.
theorem transfer_distinct_batch_fixture :
    let source : Key := ⟨10, 1⟩
    let receiver : Key := ⟨20, 2⟩
    let activeSurvivor : Key := ⟨18, 3⟩
    let queuedSurvivor : Key := ⟨16, 4⟩
    let report := record (record (record emptyReport 1 1) 2 2) 3 3
    let sourceRoot := Tree.branch 2 (.leaf source 1) (.leaf queuedSurvivor 0)
    let receiverRoot := Tree.branch 3 (.leaf activeSurvivor 0) (.leaf receiver 2)
    let queued : Cursor := ⟨7, report, sourceRoot, source, ⟨2, 0, 0, 0, 0⟩, 3⟩
    let active : Cursor := ⟨0, report, receiverRoot, receiver, ⟨3, 0, 0, 0, 0⟩, 3⟩
    let sourcePruned := some (Tree.leaf queuedSurvivor 2)
    let receiverPruned := some (Tree.leaf activeSurvivor 3)
    ∃ w : Transfer queued active,
      w.sourcePruned = sourcePruned ∧ w.receiverPruned = receiverPruned ∧
      Step queued w.sourcePost ∧ Step active w.receiverPost ∧
      Valid w.sourcePost ∧ Valid w.receiverPost ∧
      w.sourcePost.batch = 0 ∧ w.receiverPost.batch = 0 ∧
      w.sourcePost.root =
        .branch 0 (.leaf ⟨12, 1⟩ 2) (.branch 0 (.leaf activeSurvivor 3) (.leaf ⟨25, 2⟩ 3)) ∧
      w.receiverPost.root = w.sourcePost.root ∧
      readPath 0 [false] w.sourcePost.root = some w.sourcePost.row ∧
      readPath 0 [true, true] w.receiverPost.root = some w.receiverPost.row ∧
      (let stays := { w with sourceTarget := 3 }
       Step queued stays.sourcePost ∧ Step active stays.receiverPost ∧
       stays.sourcePost.batch = 7 ∧ stays.receiverPost.batch = 0 ∧
       stays.sourcePost.root = .branch 0 (.leaf ⟨12, 1⟩ 2) (.leaf queuedSurvivor 2) ∧
       stays.receiverPost.root = .branch 0 (.leaf activeSurvivor 3) (.leaf ⟨25, 2⟩ 3)) := by
  intro source receiver activeSurvivor queuedSurvivor report sourceRoot receiverRoot
    queued active sourcePruned receiverPruned
  have sourceUnique : UniqueRows sourceRoot := by
    intro a b ha hb same
    simp [sourceRoot, rows] at ha hb
    rcases ha with rfl | rfl <;> rcases hb with rfl | rfl <;>
      first | rfl | simp [source, queuedSurvivor] at same
  have receiverUnique : UniqueRows receiverRoot := by
    intro a b ha hb same
    simp [receiverRoot, rows] at ha hb
    rcases ha with rfl | rfl <;> rcases hb with rfl | rfl <;>
      first | rfl | simp [receiver, activeSurvivor] at same
  have sourceValid : Valid queued := by
    simp [Valid, queued, Cursor.row, sourceRoot, rows, effective, report, record]
  have receiverValid : Valid active := by
    simp [Valid, active, Cursor.row, receiverRoot, rows, effective, report, record]
  let w : Transfer queued active :=
    ⟨(source, 2), (receiver, 3), sourcePruned, receiverPruned, 12, 25, none,
      6, 5, 2, 5, 0, 1, by decide, by decide, Or.inl rfl, by decide, rfl, rfl, by decide,
      rfl, .separate (sourcePath := [false]) (receiverPath := [true])
        (by change 7 ≠ 0; decide) rfl rfl⟩
  have live : 0 < w.remainder := by change 0 < 4; decide
  have sourceStep := Step.transferSource w sourceUnique live
  have receiverStep := Step.transferReceiver w receiverUnique
  let stays := { w with sourceTarget := 3 }
  exact ⟨w, rfl, rfl, sourceStep, receiverStep, step_valid sourceStep sourceValid,
    step_valid receiverStep receiverValid, rfl, rfl, rfl, rfl, rfl, rfl,
    Step.transferSource stays sourceUnique live, Step.transferReceiver stays receiverUnique,
    rfl, rfl, rfl, rfl⟩

theorem fold_max (tags : List Nat) (a b : Nat) :
    tags.foldl max (max a b) = max a (tags.foldl max b) := by
  induction tags generalizing b with
  | nil => rfl
  | cons stamp tags ih =>
    simp only [List.foldl_cons, Nat.max_assoc, ih]

theorem path_stamp {tree : Tree} {path : List Bool} {key : Key} {raw : Nat} {tags : List Nat}
    (read : rawPath path tree = some (key, raw, tags)) (carry : Nat) :
    readPath carry path tree = some (key, max carry (tags.foldl max raw)) := by
  induction path generalizing tree key raw tags carry with
  | nil =>
    cases tree <;> simp_all [rawPath, readPath]
  | cons dir path ih =>
    cases tree with
    | leaf => cases dir <;> simp [rawPath] at read
    | branch stamp left right =>
      cases dir <;> simp only [rawPath, Option.map_eq_some_iff] at read
      · obtain ⟨⟨k, r, ts⟩, h, eq⟩ := read
        cases eq
        simp only [readPath, ih h, List.foldl_cons, Nat.max_comm r stamp, fold_max,
          Nat.max_assoc]
      · obtain ⟨⟨k, r, ts⟩, h, eq⟩ := read
        cases eq
        simp only [readPath, ih h, List.foldl_cons, Nat.max_comm r stamp, fold_max,
          Nat.max_assoc]

open ClaimSettlement

def bidderSlot (s : State) (bidId : Nat) : Slot :=
  (context s).owners ((context s).auction.bids bidId).bidder

-- Storage correspondence names raw reads. The effective epoch is recovered
-- from the path and the writer history, even after tags have been pushed.
structure Selected (s : State) (bidId : Nat) (t : Cursor) where
  path : List Bool
  id : (bidderSlot s bidId).id = t.key.id
  report : (context s).report = t.report
  writeTime : t.writeTime ≤ (context s).now
  tree : rawPath path t.root =
    some (⟨(bidderSlot s bidId).leaf.threshold, (bidderSlot s bidId).id⟩,
      (bidderSlot s bidId).leaf.clock.observed, (bidderSlot s bidId).leaf.ancestors)
  fields : let clock := (bidderSlot s bidId).leaf.clock
    { clock with observed := t.clock.observed } = t.clock

theorem selected_receiver {s : State} {bidId : Nat} {birth t : Cursor} {leaf : Leaf}
    (history : History birth t) (valid : Valid birth) (unique : UniqueRows t.root)
    (selected : Selected s bidId t) (live : settle (bidderSlot s bidId) = some leaf) :
    receiverRow (context s) bidId leaf = t.row ∧ leaf.clock = t.clock := by
  have path := path_stamp selected.tree 0
  rw [Nat.zero_max] at path
  have reached := replay history valid
  have row := unique _ _ (read_row path) reached.1 selected.id
  change _ = (t.key, t.clock.observed) at row
  have both := Prod.mk.inj row
  unfold settle at live
  split at live
  · contradiction
  · rw [← Option.some.inj live]
    exact ⟨row, by
      change { (bidderSlot s bidId).leaf.clock with
        observed := (bidderSlot s bidId).leaf.ancestors.foldl max (bidderSlot s bidId).leaf.clock.observed } = t.clock
      rw [both.2]
      exact selected.fields⟩

theorem selected_owner_read {s : State} {bidId : Nat} {t : Cursor} {leaf : Leaf}
    (valid : Valid t) (unique : UniqueRows t.root)
    (selected : Selected s bidId t) (live : settle (bidderSlot s bidId) = some leaf) :
    (readOwner s ((context s).auction.bids bidId).bidder) =
      readClock t.report (context s).now leaf (adverse t.report t.clock t.key.price) ∧
    leaf.clock = t.clock := by
  have ⟨row, clock⟩ := selected_receiver History.start valid unique selected live
  have price := congrArg (fun r : Row => r.1.price) row
  refine ⟨?_, clock⟩
  rw [prestate_read live]
  change readClock (context s).report (context s).now leaf (adverse (context s).report leaf.clock leaf.threshold) = _
  rw [selected.report, clock]
  change readClock t.report (context s).now leaf (adverse t.report t.clock leaf.threshold) = _
  rw [show leaf.threshold = t.key.price from price]

def RecoveryTiming (old : LiquidationRead) (oldEpoch recoveredAt : Nat)
    (later : LiquidationRead) (report : Report) (floor now : Nat) : Prop :=
  (later.observation = 0 ∧ later.auctionStart = 0 ∧ later.elapsed = 0) ∨
    (oldEpoch < later.observation ∧
      old.auctionStart ≤ recoveredAt ∧ recoveredAt ≤ report.time later.observation ∧
      later.auctionStart = max (report.time later.observation) floor ∧
      later.auctionStart ≤ now ∧ later.elapsed = now - later.auctionStart)

-- Read both committed states independently. The final price and threshold
-- are read after the whole suffix, including any intervening rekeys.
theorem same_price_exclusion {old later : State} {oldBid laterBid : Nat}
    {start beforeRecovery t : Cursor} {oldLeaf laterLeaf : Leaf} {q : Quote}
    {current next : Nat} {place : Placement}
    (startValid : Valid start) (startTimed : Timed start)
    (earlier : History start beforeRecovery)
    (atBatch : beforeRecovery.batch = batchId current next place)
    (activeCurrent : place = .current → current ≠ 0)
    (ordered : PriceOrdered beforeRecovery.root)
    (healthy : q.price ≤ beforeRecovery.key.price)
    (recoveryTime : beforeRecovery.writeTime ≤ q.time)
    (suffix : History (observeCursor beforeRecovery q) t)
    (oldUnique : UniqueRows start.root) (laterUnique : UniqueRows t.root)
    (oldSelected : Selected old oldBid start) (laterSelected : Selected later laterBid t)
    (oldLive : settle (bidderSlot old oldBid) = some oldLeaf)
    (laterLive : settle (bidderSlot later laterBid) = some laterLeaf)
    (samePrice : (context later).report.price = (context old).report.price) :
    let oldRead := (readOwner old ((context old).auction.bids oldBid).bidder)
    let laterRead := (readOwner later ((context later).auction.bids laterBid).bidder)
    (bidderSlot later laterBid).id = (bidderSlot old oldBid).id ∧
    (context later).report.price = (context old).report.price ∧
    oldRead.observation ≤ (context old).report.epoch ∧
    RecoveryTiming oldRead (context old).report.epoch q.time laterRead
      (context later).report t.clock.floor (context later).now := by
  have validBefore := replay earlier startValid
  have recovery := Step.accept q current next place atBatch activeCurrent ordered recoveryTime
  have validRecovery := step_valid recovery validBefore
  have validLater := replay suffix validRecovery
  have epochBefore := history_report_epoch earlier
  have laterEpoch : start.report.epoch < (observeCursor beforeRecovery q).report.epoch :=
    Nat.lt_succ_of_le epochBefore
  have latest := latest_after_healthy healthy validBefore.2
  have recoveredId := history_id (History.write earlier recovery)
  have sameId := (history_id suffix).trans recoveredId
  dsimp only
  refine ⟨(laterSelected.id.trans sameId).trans oldSelected.id.symm, samePrice, ?_⟩
  have timedRecovery := history_timed (History.write earlier recovery) startValid startTimed
  have timedLater := history_timed suffix validRecovery timedRecovery
  have initialTime := Nat.le_trans (history_write_time earlier) recoveryTime
  obtain ⟨readOld, oldClock⟩ := selected_owner_read startValid oldUnique oldSelected oldLive
  obtain ⟨readLater, laterClock⟩ := selected_owner_read validLater laterUnique laterSelected laterLive
  rw [readOld, readLater, oldSelected.report, laterSelected.report]
  refine ⟨adverse_at_or_before startValid, ?_⟩
  let obs := adverse t.report t.clock t.key.price
  change RecoveryTiming _ _ _ (readClock t.report (context later).now laterLeaf obs) _ _ _
  by_cases zero : obs = 0
  · exact Or.inl (by simp [readClock, zero, elapsed])
  have afterRecovery : (observeCursor beforeRecovery q).report.epoch ≤ obs := by
    -- A fresh credit can take the recovery stamp back by one, so the
    -- resulting adverse observation can be the recovery epoch itself.
    have stamp := history_after_cutoff
      (cutoff := (observeCursor beforeRecovery q).report.epoch - 1) suffix validRecovery
      (by omega) (by rw [latest]; omega)
    unfold obs adverse at zero ⊢
    split <;> rename_i condition
    · exact (zero (ite_eq_left condition)).elim
    · omega
  have recent := Nat.lt_of_lt_of_le laterEpoch afterRecovery
  have bounded : obs ≤ t.report.epoch := adverse_at_or_before validLater
  have stored := history_keeps_time suffix (Nat.le_refl (observeCursor beforeRecovery q).report.epoch)
  have atRecovery : (observeCursor beforeRecovery q).report.time
      (observeCursor beforeRecovery q).report.epoch = q.time := by
    simp [observeCursor, accepted, acceptOperatingReport, record]
  have observedAfter : q.time ≤ t.report.time obs := by
    rw [← atRecovery, ← stored]
    exact timedLater.1 _ _ afterRecovery bounded
  have oldStart : (readClock start.report (context old).now oldLeaf
      (adverse start.report start.clock start.key.price)).auctionStart ≤ q.time := by
    simp only [readClock, oldClock]
    split
    · exact Nat.zero_le _
    · apply Nat.max_le.mpr
      exact ⟨Nat.le_trans (startTimed.1 _ _ (adverse_at_or_before startValid) (Nat.le_refl _))
        (Nat.le_trans startTimed.2.1 initialTime), Nat.le_trans startTimed.2.2 initialTime⟩
  have startBound : max (t.report.time obs) t.clock.floor ≤ (context later).now :=
    Nat.le_trans (Nat.max_le.mpr ⟨Nat.le_trans (timedLater.1 _ _ bounded (Nat.le_refl _))
      timedLater.2.1, timedLater.2.2⟩) laterSelected.writeTime
  refine Or.inr ⟨recent, oldStart, observedAfter, ?_, ?_, ?_⟩
  · simp [readClock, zero, laterClock, auctionStart]
  · simpa only [readClock, zero, ite_false, laterClock, auctionStart] using startBound
  · simp [readClock, elapsed, zero]

private def recoveryFixtureState (s : Cursor) (now : Nat) : State :=
  let leaf : Leaf := ⟨⟨1, 1⟩, s.key.price, s.clock, []⟩
  let ctx : Context :=
    ⟨⟨0, 0, ⟨0, 0⟩, fun _ => ⟨7, 0, 0⟩⟩, 0, 0, leaf,
      fun _ => ⟨s.key.id, 0, leaf, false⟩, s.key.id, s.report, s.report.price, 1, now, 100⟩
  ⟨ctx, fun _ => leaf, fun _ => ⟨s.clock.penaltyTime, s.clock.paid⟩,
    fun _ => false, fun _ => 0⟩

private def recoveryFixtureStart : Cursor :=
  ⟨0, record emptyReport 9 10, .leaf ⟨5, 1⟩ 0, ⟨5, 1⟩, ⟨0, 0, 10, 0, 0⟩, 10⟩

private def recoveryFixtureQuote (delay : Nat) : Quote := ⟨4, 10 + delay, 100⟩
private def recoveryFixtureHealthy (delay : Nat) :=
  observeCursor recoveryFixtureStart (recoveryFixtureQuote delay)

private def recoveryFixtureRekey (delay : Nat) :=
  let healthy := recoveryFixtureHealthy delay
  rekey healthy 0 6 (healthy.key, 2) none none

private def recoveryFixtureRelapse (delay : Nat) :=
  observeCursor (recoveryFixtureRekey delay) ⟨9, 10 + 2 * delay, 100⟩

theorem recovery_rekey_fixture (delay : Nat) :
    let start := recoveryFixtureStart
    let final := recoveryFixtureRelapse delay
    let old := recoveryFixtureState start 10
    let later := recoveryFixtureState final (15 + 2 * delay)
    let before := readOwner old 7
    let after := readOwner later 7
    RecoveryTiming before start.report.epoch (recoveryFixtureQuote delay).time after
      final.report final.clock.floor (15 + 2 * delay) ∧
    before.observation = 1 ∧ after.observation = 3 ∧
    start.report.time before.observation = 10 ∧
    final.report.time after.observation = 10 + 2 * delay ∧
    (final.report.time after.observation = start.report.time before.observation ↔ delay = 0) ∧
    (start.report.time before.observation < final.report.time after.observation ↔ 0 < delay) ∧
    after.auctionStart = 10 + 2 * delay ∧ after.elapsed = 5 := by
  dsimp only
  have valid : Valid recoveryFixtureStart := by
    simp [Valid, Cursor.row, recoveryFixtureStart, rows, effective, record, emptyReport]
  have timed : Timed recoveryFixtureStart := by
    refine ⟨?_, by decide, by decide⟩
    intro a b ab bound
    change b ≤ 1 at bound
    change (if a = 1 then 10 else 0) ≤ (if b = 1 then 10 else 0)
    split <;> split <;> omega
  have uniqueStart : UniqueRows recoveryFixtureStart.root := by
    intro a b ha hb _
    simp [recoveryFixtureStart, rows] at ha hb
    exact ha.trans hb.symm
  have uniqueHealthy : UniqueRows (recoveryFixtureHealthy delay).root := by
    intro a b ha hb _
    change a ∈ [(⟨5, 1⟩, 2)] at ha
    change b ∈ [(⟨5, 1⟩, 2)] at hb
    simp at ha hb
    exact ha.trans hb.symm
  have uniqueFinal : UniqueRows (recoveryFixtureRelapse delay).root := by
    intro a b ha hb _
    change a ∈ [(⟨6, 1⟩, 2)] at ha
    change b ∈ [(⟨6, 1⟩, 2)] at hb
    simp at ha hb
    exact ha.trans hb.symm
  have rekeyed : Step (recoveryFixtureHealthy delay) (recoveryFixtureRekey delay) :=
    .replace (path := []) (retained := 0) (commitment := 1) uniqueHealthy rfl rfl (by decide)
  have relapsed : Step (recoveryFixtureRekey delay) (recoveryFixtureRelapse delay) :=
    .accept ⟨9, 10 + 2 * delay, 100⟩ 0 1 .active rfl (by simp) trivial
      (show 10 + delay ≤ 10 + 2 * delay by omega)
  have oldSelected : Selected (recoveryFixtureState recoveryFixtureStart 10) 0 recoveryFixtureStart :=
    ⟨[], rfl, rfl, Nat.le_refl _, rfl, rfl⟩
  have laterSelected : Selected (recoveryFixtureState (recoveryFixtureRelapse delay) (15 + 2 * delay))
      0 (recoveryFixtureRelapse delay) :=
    ⟨[], rfl, rfl, Nat.add_le_add_right (by decide) _, rfl, rfl⟩
  have timing := same_price_exclusion (place := .active) (current := 0) (next := 1)
    (q := recoveryFixtureQuote delay) valid timed History.start rfl (by simp) trivial (show 4 ≤ 5 by decide)
    (Nat.le_add_right ..) (History.write (History.write History.start rekeyed) relapsed)
    uniqueStart uniqueFinal oldSelected laterSelected rfl rfl rfl
  have result := timing.2.2.2
  refine ⟨result, rfl, rfl, rfl, rfl, ?_, ?_, ?_, ?_⟩
  · change (10 + 2 * delay = 10 ↔ delay = 0)
    omega
  · change (10 < 10 + 2 * delay ↔ 0 < delay)
    omega
  · change max (10 + 2 * delay) 10 = 10 + 2 * delay
    exact Nat.max_eq_left (Nat.le_add_right ..)
  · change 15 + 2 * delay - max (10 + 2 * delay) 10 = 5
    rw [Nat.max_eq_left (Nat.le_add_right ..)]
    omega

-- In batch zero the cohort is edited first. Its full-consumption branch
-- removes it, while a positive remainder reinserts it at its original key.
theorem cohort_frame {t : Cursor} {ctx : Context} {bidId caller : Nat}
    {path : List Bool} {cohort : Row} {pruned : Option Tree} {next : Tree}
    (source : cohort.1.id = ctx.cohortId) (distinct : t.key.id ≠ ctx.cohortId)
    (detach : remove 0 path t.root = some (cohort, pruned))
    (reinsert : putBack cohort cohort.1.price
      (decide (0 < (runClaim ctx bidId caller).remaining)) pruned = some next) :
    Step t { t with root := next } :=
  .frame (.other detach (fun eq => distinct (eq.symm.trans source)) reinsert)

-- Read the pre-claim slot, then detach the same ID from the root after the
-- cohort edit. In a separate batch the edit on the tracked root is a stutter.
theorem winning_credit {s : State} {bidId caller : Nat} {birth t : Cursor} {leaf : Leaf}
    {edited : Tree} {path : List Bool} {taken : Row} {pruned other : Option Tree} {retained : Nat}
    (history : History birth t) (valid : Valid birth) (unique : UniqueRows t.root)
    (selected : Selected s bidId t) (live : settle (bidderSlot s bidId) = some leaf)
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (edit : Edit t.key t.root edited) (uniqueEdited : UniqueRows edited)
    (detach : remove 0 path edited = some (taken, pruned)) (id : taken.1.id = t.key.id) :
    let ctx := context s
    let claim := runClaim ctx bidId caller
    let kept := if t.batch = 0 then retained else retained + claim.share.commitment
    let batch := BirthWrites.reinsertBatch t.batch kept claim.receiver.capital.commitment
    let post := merge { t with root := edited } ctx leaf batch claim.receiver.threshold taken pruned other
    History birth post ∧ Valid post ∧ (claimOne s bidId caller).1 = post.key.id := by
  let ctx := context s
  have ⟨row, clock⟩ := selected_receiver history valid unique selected live
  have key := congrArg Prod.fst row
  have step : Step { t with root := edited } _ :=
    .credit (retained := retained) (other := other) ctx bidId caller leaf
      selected.writeTime selected.report live clock key uniqueEdited detach id
  have through := History.write (History.write history (Step.frame edit)) step
  have claimId := (ClaimComparison.merged_read (caller := caller) win first live).1
  exact ⟨through, replay through valid, claimId.trans selected.id⟩

-- The batch-zero base is the root after the cohort has been removed or
-- reinserted. The new leaf's final stamp is the overwrite after allocation.
def claimBirth (ctx : Context) (bidId caller : Nat) (base : Option Tree) : Cursor :=
  let moved := runClaim ctx bidId caller
  let key : Key := ⟨moved.receiver.threshold, moved.id⟩
  let allocated := insert (key, 0) base
  ⟨0, ctx.report, writeEpoch key.id moved.receiver.clock.observed allocated, key, moved.receiver.clock, ctx.now⟩

theorem winning_birth {s : State} {bidId caller last : Nat} (base : Option Tree)
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (empty : settle (bidderSlot s bidId) = none)
    (cohortHistory : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last) :
    let ctx := context s
    let birth := claimBirth ctx bidId caller base
    let (id, post) := claimOne s bidId caller
    Valid birth ∧ id = birth.key.id ∧ id = ctx.lastId + 1 ∧
    (post.context.owners (ctx.auction.bids bidId).bidder).id = id ∧
    (post.index id).clock = birth.clock ∧
    birth.clock.observed = (touch ctx.cohort).clock.observed ∧
    birth.clock.mutation = (touch ctx.cohort).clock.mutation := by
  have writes := first_claim_writes (caller := caller) win first
  have frame := standalone_frame (context s) bidId caller empty
  dsimp only at writes frame ⊢
  refine ⟨⟨insert_written _ 0 _ _, ?_⟩, writes.1,
    writes.1.trans frame.1, writes.2.1, congrArg Leaf.clock writes.2.2.2.2.2.2.1, ?_, ?_⟩
  · change effective (runClaim (context s) bidId caller).receiver.clock ≤ (context s).report.epoch
    rw [frame.2.2.2]
    exact (history_bounds cohortHistory).1
  · have eq := congrArg Clock.observed frame.2.2.2
    exact eq
  · have eq := congrArg Clock.mutation frame.2.2.2
    exact eq

theorem standalone_then_merge {s later : State} {bidId caller last nextBid nextCaller : Nat}
    {base : Option Tree} {t : Cursor} {leaf : Leaf}
    {edited : Tree} {path : List Bool} {taken : Row} {pruned other : Option Tree} {retained : Nat}
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (empty : settle (bidderSlot s bidId) = none)
    (cohortHistory : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last)
    (different : ((touch (context s).cohort).clock.observed, (touch (context s).cohort).clock.mutation) ≠
      (0, (context s).report.epoch))
    (history : History (claimBirth (context s) bidId caller base) t)
    (unique : UniqueRows t.root)
    (selected : Selected later nextBid t) (live : settle (bidderSlot later nextBid) = some leaf)
    (nextWin : Winning (context later) nextBid) (nextFirst : later.claimed nextBid = false)
    (edit : Edit t.key t.root edited) (uniqueEdited : UniqueRows edited)
    (detach : remove 0 path edited = some (taken, pruned)) (id : taken.1.id = t.key.id) :
    let birth := claimBirth (context s) bidId caller base
    let ctx := context later
    let claim := runClaim ctx nextBid nextCaller
    let kept := if t.batch = 0 then retained else retained + claim.share.commitment
    let batch := BirthWrites.reinsertBatch t.batch kept claim.receiver.capital.commitment
    let post := merge { t with root := edited } ctx leaf batch claim.receiver.threshold taken pruned other
    birth.clock ≠ initialClock birth.report ∧
    History birth post ∧ Valid post ∧
    (claimOne later nextBid nextCaller).1 = (claimOne s bidId caller).1 := by
  obtain ⟨valid, bornId, _, _, _, observed, mutation⟩ :=
    winning_birth (caller := caller) base win first empty cohortHistory
  obtain ⟨through, postValid, mergedId⟩ := winning_credit (caller := nextCaller)
    (other := other) (retained := retained) history valid unique selected live nextWin nextFirst
    edit uniqueEdited detach id
  refine ⟨?_, through, postValid, mergedId.trans ((history_id through).trans bornId.symm)⟩
  intro same
  apply different
  rw [← observed, ← mutation, same]
  rfl

theorem winning_receiver {s : State} {bidId caller : Nat} {birth t : Cursor} {leaf : Leaf}
    (history : History birth t) (valid : Valid birth) (unique : UniqueRows t.root)
    (selected : Selected s bidId t) (live : settle (bidderSlot s bidId) = some leaf)
    (win : Winning (context s) bidId) (first : s.claimed bidId = false) :
    let ctx := context s
    let out := (runClaim ctx bidId caller).receiver
    let result := claimOne s bidId caller
    effective leaf.clock ≤ ctx.report.epoch ∧
    result.1 = t.key.id ∧
    out.clock = sourceMergeClock ctx t.clock out.threshold ∧
    readOwner result.2 (ctx.auction.bids bidId).bidder =
      readClock ctx.report ctx.now out (adverse ctx.report out.clock out.threshold) := by
  have ⟨_, clock⟩ := selected_receiver history valid unique selected live
  have ⟨id, read⟩ := ClaimComparison.merged_read (caller := caller) win first live
  have merged := (merge_frame (context s) bidId caller live).2.2.2
  exact ⟨by rw [clock, selected.report]; exact (replay history valid).2,
    id.trans selected.id, clock ▸ merged, read⟩

-- Each endpoint supplies its own committed slot and physical path at the
-- claim and after recovery. The recovery prefix starts at the claim write.
structure ClaimRecovery (start : Cursor) where
  claimState : State
  laterState : State
  bid : Nat
  laterBid : Nat
  caller : Nat
  atClaim : Cursor
  beforeRecovery : Cursor
  afterRecovery : Cursor
  leaf : Leaf
  laterLeaf : Leaf
  edited : Tree
  detachPath : List Bool
  taken : Row
  pruned : Option Tree
  other : Option Tree
  retained : Nat
  quote : Quote
  current : Nat
  next : Nat
  place : Placement
  prefixHistory : History start atClaim
  uniqueClaim : UniqueRows atClaim.root
  claimSelected : Selected claimState bid atClaim
  claimLive : settle (bidderSlot claimState bid) = some leaf
  win : Winning (context claimState) bid
  first : claimState.claimed bid = false
  edit : Edit atClaim.key atClaim.root edited
  uniqueEdited : UniqueRows edited
  detach : remove 0 detachPath edited = some (taken, pruned)
  id : taken.1.id = atClaim.key.id
  through : let ctx := context claimState
    let claim := runClaim ctx bid caller
    let kept := if atClaim.batch = 0 then retained else retained + claim.share.commitment
    let batch := BirthWrites.reinsertBatch atClaim.batch kept claim.receiver.capital.commitment
    History (merge { atClaim with root := edited } ctx leaf batch claim.receiver.threshold
      taken pruned other) beforeRecovery
  atBatch : beforeRecovery.batch = batchId current next place
  activeCurrent : place = .current → current ≠ 0
  ordered : PriceOrdered beforeRecovery.root
  healthy : quote.price ≤ beforeRecovery.key.price
  recoveryTime : beforeRecovery.writeTime ≤ quote.time
  suffix : History (observeCursor beforeRecovery quote) afterRecovery
  laterUnique : UniqueRows afterRecovery.root
  laterSelected : Selected laterState laterBid afterRecovery
  laterLive : settle (bidderSlot laterState laterBid) = some laterLeaf
  samePrice : (context laterState).report.price = (context claimState).report.price

def ClaimRecovery.result {start : Cursor} (trace : ClaimRecovery start) (id : Nat) : Prop :=
  let old := context trace.claimState
  let later := context trace.laterState
  let oldRead := (readOwner trace.claimState (old.auction.bids trace.bid).bidder)
  let laterRead := (readOwner trace.laterState (later.auction.bids trace.laterBid).bidder)
  (claimOne trace.claimState trace.bid trace.caller).1 = id ∧
  (bidderSlot trace.laterState trace.laterBid).id = id ∧
  oldRead.observation ≤ old.report.epoch ∧
  RecoveryTiming oldRead old.report.epoch trace.quote.time laterRead later.report
    trace.afterRecovery.clock.floor later.now ∧
  let out := (runClaim old trace.bid trace.caller).receiver
  out.clock = sourceMergeClock old trace.atClaim.clock out.threshold ∧
  readOwner (claimOne trace.claimState trace.bid trace.caller).2
    (old.auction.bids trace.bid).bidder =
      readClock old.report old.now out (adverse old.report out.clock out.threshold)

theorem history_append {a b c : Cursor} (initial : History a b) (tail : History b c) :
    History a c := by
  induction tail with
  | start => exact initial
  | write _ step ih => exact History.write ih step

theorem claim_then_recovery {start : Cursor} (trace : ClaimRecovery start) (valid : Valid start) (timed : Timed start) :
    trace.result start.key.id := by
  have atClaim := replay trace.prefixHistory valid
  obtain ⟨credited, _, id⟩ := winning_credit (caller := trace.caller) (other := trace.other)
    (retained := trace.retained) History.start atClaim trace.uniqueClaim trace.claimSelected
    trace.claimLive trace.win trace.first trace.edit trace.uniqueEdited trace.detach trace.id
  have earlier := history_append credited trace.through
  obtain ⟨sameId, _, bound, recent⟩ := same_price_exclusion atClaim (history_timed trace.prefixHistory valid timed)
    earlier trace.atBatch
    trace.activeCurrent trace.ordered trace.healthy trace.recoveryTime trace.suffix trace.uniqueClaim trace.laterUnique
    trace.claimSelected trace.laterSelected trace.claimLive trace.laterLive trace.samePrice
  have tracked := history_id trace.prefixHistory
  obtain ⟨_, _, clock, read⟩ := winning_receiver (caller := trace.caller) History.start
    atClaim trace.uniqueClaim trace.claimSelected trace.claimLive trace.win trace.first
  exact ⟨id.trans tracked, sameId.trans (trace.claimSelected.id.trans tracked), bound, recent, clock, read⟩

theorem transfer_then_claim_and_recovery {source receiver : Cursor} (w : Transfer source receiver)
    (sourceValid : Valid source) (receiverValid : Valid receiver)
    (sourceTimed : Timed source) (receiverTimed : Timed receiver)
    (sourceUnique : UniqueRows source.root) (receiverUnique : UniqueRows receiver.root)
    (live : 0 < w.remainder)
    (sourceTrace : ClaimRecovery w.sourcePost) (receiverTrace : ClaimRecovery w.receiverPost) :
    sourceTrace.result w.sourceRow.1.id ∧ receiverTrace.result w.receiverRow.1.id := by
  exact ⟨w.sourceId.symm ▸ claim_then_recovery sourceTrace
      (step_valid (.transferSource w sourceUnique live) sourceValid) sourceTimed,
    w.receiverId.symm ▸ claim_then_recovery receiverTrace
      (step_valid (.transferReceiver w receiverUnique) receiverValid) receiverTimed⟩

-- Reuse the matched-principal comparison with the effective stamp obtained
-- from the path. Earlier mutations and path pushes can precede this claim.
theorem winning_fresh_timing {s : State} {bidId caller last : Nat} {birth t : Cursor} {leaf : Leaf}
    (history : History birth t) (valid : Valid birth) (unique : UniqueRows t.root)
    (selected : Selected s bidId t) (live : settle (bidderSlot s bidId) = some leaf)
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (cohortHistory : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last)
    (ordered : last ≤ (context s).now)
    (latest : effective t.clock = t.report.epoch)
    (before : leaf.threshold = maxPrice leaf.capital (context s).multiplier)
    (healthy : (context s).report.price ≤ leaf.threshold)
    (after : (runClaim (context s) bidId caller).receiver.threshold < (context s).report.price) :
    let ctx := context s
    let out := (runClaim ctx bidId caller).receiver
    let other := (runClaim (context (ClaimComparison.bidderAlone s bidId)) bidId caller).receiver
    let obs := adverse ctx.report other.clock other.threshold
    let actual := readOwner (claimOne s bidId caller).2 (ctx.auction.bids bidId).bidder
    (claimOne s bidId caller).1 = t.key.id ∧
    actual.observation = ctx.report.epoch ∧ actual.auctionStart = ctx.now ∧
    actual.elapsed = 0 ∧ actual.paid = 0 ∧ obs ≠ 0 ∧
    ∀ now principal, elapsed ctx.report out.clock ctx.report.epoch now = now - ctx.now ∧
      vested principal 0 (elapsed ctx.report out.clock ctx.report.epoch now) ≤
        vested principal 0 (elapsed ctx.report other.clock obs now) := by
  let ctx := context s
  let out := (runClaim ctx bidId caller).receiver
  let other := (runClaim (context (ClaimComparison.bidderAlone s bidId)) bidId caller).receiver
  let fill := filled ctx.auction (ctx.auction.bids bidId)
  have ⟨_, clock⟩ := selected_receiver history valid unique selected live
  have stamp : effective leaf.clock = ctx.report.epoch := by rw [clock, selected.report, latest]
  have ⟨_, capital, threshold, mergedClock⟩ := merge_frame ctx bidId caller live
  have price : out.threshold = maxPrice (combined leaf.capital fill ctx.auction.perLot) ctx.multiplier := by
    change (runClaim ctx bidId caller).receiver.threshold = _
    rw [threshold, capital]
    rfl
  have empty := ClaimComparison.alone_empty s bidId
  have solo := standalone_frame (context (ClaimComparison.bidderAlone s bidId)) bidId caller empty
  have soloPrice : other.threshold = maxPrice (lots fill ctx.auction.perLot) ctx.multiplier := by
    change (runClaim (context (ClaimComparison.bidderAlone s bidId)) bidId caller).receiver.threshold = _
    rw [solo.2.2.1]
    exact win.gridPrice.trans (aligned_lot_price _ _ _ win.positive win.aligned).symm
  have soloClock : other.clock = splitClock (touch ctx.cohort).clock := solo.2.2.2
  rw [win.gridPrice] at cohortHistory
  have compare := fun now principal => same_bid_no_faster leaf.clock leaf.capital ctx.auction.perLot
    fill ctx.multiplier ctx.now now ctx.validUntil principal win.positive win.multiplier
    (settled_live live) win.commitment win.aligned cohortHistory ordered stamp (before ▸ healthy)
    (price ▸ after)
  have ⟨_, nonzero, _, _, epoch, penalty, _, _⟩ := compare ctx.now 0
  have time := Nat.le_trans ((history_bounds cohortHistory).2.2.2 _ (Nat.le_refl _)) ordered
  have nonzeroEpoch : ctx.report.epoch ≠ 0 := by
    have := (history_bounds cohortHistory).2.2.1
    have lotAdverse : ctx.report.price > maxPrice (lots fill ctx.auction.perLot) ctx.multiplier := by
      change adverse ctx.report (splitClock (touch ctx.cohort).clock) _ ≠ 0 at nonzero
      unfold adverse at nonzero
      split at nonzero
      · contradiction
      · omega
    rw [aligned_lot_price _ _ _ win.positive win.aligned] at lotAdverse
    have bounded : effective (touch ctx.cohort).clock < ctx.report.epoch := this lotAdverse
    exact Nat.ne_of_gt (Nat.lt_of_le_of_lt (Nat.zero_le _) bounded)
  have equations :
      out.clock = mergeClock ctx.report leaf.clock out.threshold ctx.now ctx.validUntil := by
    exact mergedClock.trans (merge_clock_on_source_domain win.prices _ _)
  have starts : auctionStart ctx.report out.clock ctx.report.epoch = ctx.now := by
    change ctx.report.time ctx.report.epoch ≤ ctx.now at time
    rw [equations]
    change out.threshold < ctx.report.price at after
    simp [mergeClock, stamp, after, Nat.not_le.mpr after, auctionStart, Nat.max_eq_right time]
  have ⟨id, actual⟩ := ClaimComparison.merged_read (caller := caller) win first live
  change _ = readClock ctx.report ctx.now out (adverse ctx.report out.clock out.threshold) at actual
  have outputEpoch : adverse ctx.report out.clock out.threshold = ctx.report.epoch := by
    rw [equations, price]
    exact epoch
  have outputPaid : paid ctx.report out.clock ctx.report.epoch = 0 := by
    rw [equations, price]
    exact penalty
  have ages (now principal : Nat) :
      elapsed ctx.report out.clock ctx.report.epoch now = now - ctx.now ∧
      vested principal 0 (elapsed ctx.report out.clock ctx.report.epoch now) ≤
        vested principal 0 (elapsed ctx.report other.clock (adverse ctx.report other.clock other.threshold) now) := by
    rw [equations, price, soloClock, soloPrice]
    exact (compare now principal).2.2.2.2.2.2
  dsimp only
  rw [actual, outputEpoch]
  simpa only [readClock, ite_eq_right nonzeroEpoch, starts, outputPaid, (ages ctx.now 0).1,
    Nat.sub_self, true_and, and_true, ctx] using
    (show (claimOne s bidId caller).1 = t.key.id ∧
        adverse ctx.report other.clock other.threshold ≠ 0 ∧ _ from
      ⟨id.trans selected.id, by rw [soloClock, soloPrice]; exact nonzero, ages⟩)

#print axioms transfer_reports
#print axioms mismatched_reports
#print axioms transfer_rows
#print axioms transfer_distinct_batches
#print axioms birth_valid
#print axioms seal_valid
#print axioms detach_selected
#print axioms merge_bound
#print axioms step_valid
#print axioms replay
#print axioms selected_epoch
#print axioms latest_after_healthy
#print axioms step_after_cutoff
#print axioms history_after_cutoff
#print axioms history_report_epoch
#print axioms adverse_at_or_before
#print axioms step_timed
#print axioms history_timed
#print axioms history_write_time
#print axioms history_keeps_time
#print axioms selected_owner_read
#print axioms same_price_exclusion
#print axioms recovery_rekey_fixture

#print axioms fold_max
#print axioms path_stamp
#print axioms selected_receiver
#print axioms cohort_frame
#print axioms history_append
#print axioms claim_then_recovery
#print axioms transfer_then_claim_and_recovery
#print axioms winning_credit
#print axioms winning_receiver
#print axioms winning_fresh_timing

#print axioms transfer_distinct_batch_fixture
#print axioms transfer_same_batch_fixture
#print axioms history_id
#print axioms winning_birth
#print axioms standalone_then_merge

end Inv10.ReceiverHistory
