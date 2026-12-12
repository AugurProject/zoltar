import Inv08Prefix
import Inv08Expired
import Mathlib.Algebra.BigOperators.Group.List.Basic

namespace Inv08.Current

-- Source adaptation of Inv08SearchExecution.selected and the arithmetic from
-- Inv08SearchBoundary. No historical contract modules are imported.
def selected (ends : Nat → Nat) (tm settled last : Nat) :=
  if last=0 ∨ ends last≤tm then last
  else if tm<ends (settled+1) then settled
  else search ends tm 48 (settled+1) last

private theorem searchAgrees (f g : Nat → Nat) (tm k lo hi : Nat)
    (same : ∀ i, lo≤i → i≤hi → f i=g i) : search f tm k lo hi=search g tm k lo hi := by
  induction k generalizing lo hi with
  | zero => rfl
  | succ k ih =>
    simp only [search]
    by_cases run : lo<hi
    · rw [ite_eq_left run,ite_eq_left run]
      have bounds : lo<middle lo hi ∧ middle lo hi≤hi := by unfold middle; omega
      rw [same _ (by omega) bounds.2]
      split
      · exact ih _ _ (fun i l h => same i (by omega) h)
      · exact ih _ _ (fun i l h => same i l (by omega))
    · rw [ite_eq_right run,ite_eq_right run]

/-- Only funded record IDs 1 through last are ordered. The Solidity mapping
beyond the last ID contains zeroes, so no monotonicity is required there. -/
theorem selectedBoundary (ends : Nat → Nat) (tm settled last : Nat)
    (ordered : settled≤last) (paid : settled=0 ∨ ends settled≤tm) (fit : last<2^48)
    (sorted : ∀ i j, 0<i → i≤j → j≤last → ends i≤ends j) :
    let q := selected ends tm settled last
    settled≤q ∧ q≤last ∧ ∀ i, 0<i → i≤last → (ends i≤tm ↔ i≤q) := by
  dsimp only [selected]
  by_cases top : last=0 ∨ ends last≤tm
  · rw [ite_eq_left top]
    refine ⟨ordered,le_rfl,?_⟩
    intro i pos hi
    exact iff_of_true (by rcases top with h|h; omega; exact le_trans (sorted i last pos hi le_rfl) h) hi
  · rw [ite_eq_right top]
    have lt : settled<last := by
      by_contra h
      have eq : settled=last := by omega
      rw [←eq] at top; exact top paid
    have paidPrefix : ∀ i, 0<i → i≤settled → ends i≤tm := by
      intro i pos hi
      rcases paid with zero|ok
      · omega
      · exact le_trans (sorted i settled pos hi ordered) ok
    by_cases next : tm<ends (settled+1)
    · rw [ite_eq_left next]
      refine ⟨le_rfl,ordered,?_⟩
      intro i pos hi
      refine ⟨fun e => ?_,paidPrefix i pos⟩
      by_contra later
      have := sorted (settled+1) i (by omega) (by omega) hi
      omega
    · rw [ite_eq_right next]
      let low := settled+1
      let bounded := fun i => ends (max low (min i last))
      have monotone : Monotone bounded := by
        intro i j h
        apply sorted _ _ (by dsimp [low]; omega) (by omega) (by dsimp [low]; omega)
      have within (i : Nat) (l : low≤i) (h : i≤last) : bounded i=ends i := by simp [bounded,min_eq_left h,max_eq_right l]
      have base : bounded low≤tm := by rw [within low le_rfl lt]; exact Nat.le_of_not_gt next
      have h := binaryBoundary bounded tm 48 low last (by omega) lt base monotone
      dsimp only at h
      rw [searchAgrees bounded ends tm 48 low last within] at h
      obtain ⟨l,u,edge⟩ := h
      refine ⟨by dsimp [low] at l; omega,u,?_⟩
      intro i pos hi
      by_cases beyond : low≤i
      · simpa [within i beyond hi] using edge i beyond hi
      · have early : i≤settled := by dsimp [low] at beyond; omega
        exact iff_of_true (paidPrefix i pos early) (le_trans (Nat.le_of_not_ge beyond) l)

/-- The guarded Solidity midpoint and both branch updates fit in uint48. -/
theorem midpointFits (low high : Nat) (positive : 0 < low)
    (loop : low < high) (fit : high < 2^48) :
    high - low + 1 < 2^48 ∧ low < middle low high ∧ middle low high ≤ high := by
  unfold middle
  omega

/-- The unfuelled loop with the same branch updates terminates by interval width. -/
def expiryLoop (endAt : Nat → Nat) (time low high : Nat) : Nat :=
  if loop : low < high then
    let mid := middle low high
    if endAt mid ≤ time then expiryLoop endAt time mid high
    else expiryLoop endAt time low (mid - 1)
  else low
termination_by high - low
decreasing_by all_goals dsimp [mid, middle]; omega

theorem search_loop (endAt : Nat → Nat) (time fuel low high : Nat)
    (width : high - low < 2^fuel) :
    search endAt time fuel low high = expiryLoop endAt time low high := by
  induction fuel generalizing low high with
  | zero =>
    rw [search, expiryLoop]
    have stop : ¬ low < high := by simp at width; omega
    rw [dite_eq_right stop]
  | succ fuel ih =>
    rw [search, expiryLoop]
    by_cases loop : low < high
    · rw [ite_eq_left loop, dite_eq_left loop]
      rw [Nat.pow_succ] at width
      dsimp only
      by_cases branch : endAt (middle low high) ≤ time
      · rw [ite_eq_left branch, ite_eq_left branch]
        apply ih
        unfold middle
        omega
      · rw [ite_eq_right branch, ite_eq_right branch]
        apply ih
        unfold middle
        omega
    · rw [ite_eq_right loop, dite_eq_right loop]

def expirySearch (endAt : Nat → Nat) (time settled last : Nat) :=
  if last = 0 ∨ endAt last ≤ time then last
  else if time < endAt (settled + 1) then settled
  else expiryLoop endAt time (settled + 1) last

theorem selected_eq_search (endAt : Nat → Nat) (time settled last : Nat) (fit : last < 2^48) :
    selected endAt time settled last = expirySearch endAt time settled last := by
  unfold selected expirySearch
  rw [search_loop _ _ _ _ _ (by omega)]

structure Deposit where
  id : Nat
  stream : Stream

structure Record where
  endAt : Nat := 0
  rate : Nat := 0
  weight : Nat := 0

structure State where
  duration : Nat
  through : Nat
  last : Nat := 0
  settled : Nat := 0
  outstanding : Nat := 0
  cursor : Nat := 0
  records : Nat → Record := fun _ => {}

def streams (history : List Deposit) := history.map Deposit.stream

def fundedPrefix (history : List Deposit) (id : Nat) :=
  streams (history.filter fun entry => entry.id ≤ id)

def ends (s : State) (id : Nat) := (s.records id).endAt

def vested (s : State) (history : List Deposit) (t : Nat) :=
  (integral s.duration t (streams history) - baseline (streams history)) / s.duration

structure Represents (s : State) (history : List Deposit) (paid : Nat) : Prop where
  positive : 0 < s.duration
  lastFit : s.last < 2^48
  settledBound : s.settled ≤ s.last
  settledEnd : s.settled = 0 ∨ ends s s.settled ≤ s.through
  sorted : ∀ i j, 0 < i → i ≤ j → j ≤ s.last → ends s i ≤ ends s j
  indexBound : ∀ i ≤ s.last, i ≤ ends s i
  sentinel : s.records 0 = {}
  entry : ∀ f ∈ history, 0 < f.id ∧ f.id ≤ s.last ∧ f.stream.fundedAt ≤ s.through ∧
    ends s f.id = f.stream.fundedAt + s.duration
  existsEntry : ∀ i, 0 < i → i ≤ s.last → ∃ f ∈ history, f.id = i
  rate : ∀ i ≤ s.last, (s.records i).rate = totalRate (fundedPrefix history i)
  weight : ∀ i ≤ s.last, (s.records i).weight = weightedEnds s.duration (fundedPrefix history i)
  cursor : s.cursor = baseline (streams history) + paid * s.duration
  outstanding : s.outstanding + paid = totalRate (streams history)
  paid : paid = vested s history s.through

def genesis (duration timestamp : Nat) : State :=
  { duration := duration, through := timestamp }

theorem initialized (positive : 0 < d) : Represents (genesis d t) [] 0 := by
  constructor <;> simp [genesis, ends, fundedPrefix, streams, vested, baseline, integral,
    totalRate, weightedEnds, positive]
  omega

def expiryId (s : State) (t : Nat) :=
  selected (ends s) t s.settled s.last

def numerator (s : State) (t id : Nat) :=
  ((s.records s.last).rate - (s.records id).rate) * t + (s.records id).weight

def preview (s : State) (t : Nat) :=
  (numerator s t (expiryId s t) - s.cursor) / s.duration

def release (s : State) (t : Nat) : State :=
  { s with through := t, settled := expiryId s t,
           cursor := s.cursor + preview s t * s.duration,
           outstanding := s.outstanding - preview s t }

def checkpoint (s : State) (wall : Nat) : State × Nat :=
  if s.through < wall then (release s wall, preview s wall) else (s, 0)

def nextId (s : State) :=
  if ends s s.last = s.through + s.duration then s.last else s.last + 1

def addStream (s : State) (amount : Nat) : State :=
  let old := s.records s.last
  let endAt := s.through + s.duration
  let id := nextId s
  { s with last := id, outstanding := s.outstanding + amount,
           cursor := s.cursor + amount * s.through,
           records := fun i =>
             if i = id then ⟨endAt, old.rate + amount, old.weight + amount * endAt⟩
             else s.records i }

theorem expiryBoundary (h : Represents s history paid) (forward : s.through ≤ t) :
    s.settled ≤ expiryId s t ∧ expiryId s t ≤ s.last ∧
      ∀ i, 0 < i → i ≤ s.last → (ends s i ≤ t ↔ i ≤ expiryId s t) :=
  selectedBoundary _ _ _ _ h.settledBound
    (h.settledEnd.imp_right (fun bound => bound.trans forward)) h.lastFit h.sorted

theorem fullPrefix (h : Represents s history paid) : fundedPrefix history s.last = streams history := by
  unfold fundedPrefix
  rw [List.filter_eq_self.mpr]
  intro f mem
  exact decide_eq_true (h.entry f mem).2.1

theorem prefixRateBound (history : List Deposit) (id : Nat) :
    totalRate (fundedPrefix history id) ≤ totalRate (streams history) := by
  induction history with
  | nil => exact le_rfl
  | cons f tail ih =>
    by_cases included : f.id ≤ id
    · simpa [fundedPrefix, streams, totalRate, included] using Nat.add_le_add_left ih f.stream.budget
    · simpa [fundedPrefix, streams, totalRate, included] using
        ih.trans (Nat.le_add_left (totalRate (streams tail)) f.stream.budget)

theorem splitIntegral (history : List Deposit) (d t id : Nat)
    (boundary : ∀ f ∈ history, f.stream.fundedAt + d ≤ t ↔ f.id ≤ id) :
    integral d t (streams history) =
      (totalRate (streams history) - totalRate (fundedPrefix history id)) * t +
        weightedEnds d (fundedPrefix history id) := by
  have partition := List.filter_append_perm (fun x : Deposit => decide (x.id ≤ id)) history
  let early := fundedPrefix history id
  let late := streams (history.filter fun x => !(decide (x.id ≤ id)))
  have perm : (early ++ late).Perm (streams history) := by
    simpa [early, late, fundedPrefix, streams] using partition.map Deposit.stream
  have past : ∀ f ∈ early, f.fundedAt + d ≤ t := by
    intro f m
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp m
    obtain ⟨mem, before⟩ := List.mem_filter.mp hx
    exact (boundary x mem).mpr (of_decide_eq_true before)
  have future : ∀ f ∈ late, t ≤ f.fundedAt + d := by
    intro f m
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp m
    obtain ⟨mem, after⟩ := List.mem_filter.mp hx
    have later : ¬ x.id ≤ id := by simpa using after
    exact Nat.le_of_lt (Nat.lt_of_not_ge (fun expiry => later ((boundary x mem).mp expiry)))
  have rates : totalRate (early ++ late) = totalRate (streams history) :=
    (perm.map Stream.budget).sum_eq
  have values : integral d t (early ++ late) = integral d t (streams history) :=
    (perm.map _).sum_eq
  rw [← values, prefixIntegral d t early late past future, rates]

theorem numerator_eq (h : Represents s history paid) (forward : s.through ≤ t) :
    numerator s t (expiryId s t) = integral s.duration t (streams history) := by
  obtain ⟨_, bound, edge⟩ := expiryBoundary h forward
  rw [numerator, h.rate _ le_rfl, h.rate _ bound, h.weight _ bound, fullPrefix h]
  symm
  apply splitIntegral
  intro f mem
  obtain ⟨pos, fit, _, time⟩ := h.entry f mem
  rw [← time]
  exact edge _ pos fit

theorem cursor_le_integral (h : Represents s history paid) (forward : s.through ≤ t) :
    s.cursor ≤ integral s.duration t (streams history) := by
  apply Nat.le_trans _ (monotone _ _ _ _ forward)
  rw [h.cursor, h.paid]
  unfold vested
  have le := Nat.div_mul_le_self
    (integral s.duration s.through (streams history) - baseline (streams history)) s.duration
  have base := afterFunding s.duration s.through (streams history) (by
    intro f mem
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp mem
    exact (h.entry x hx).2.2.1)
  omega

theorem preview_total (h : Represents s history paid) (forward : s.through ≤ t) :
    paid + preview s t = vested s history t := by
  rw [preview, numerator_eq h forward, h.cursor]
  apply next _ _ _ _ h.positive
  simpa only [h.cursor] using cursor_le_integral h forward

theorem vested_bound (h : Represents s history paid) :
    vested s history t ≤ totalRate (streams history) := by
  let endTime := max t (s.through + s.duration)
  have expiredAll : ∀ f ∈ streams history, f.fundedAt + s.duration ≤ endTime := by
    intro f mem
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp mem
    exact (Nat.add_le_add_right (h.entry x hx).2.2.1 _).trans (le_max_right _ _)
  have cap := expired s.duration endTime (streams history) expiredAll
  have le := monotone s.duration t endTime (streams history) (le_max_left _ _)
  unfold vested
  apply Nat.le_trans (Nat.div_le_div_right (Nat.sub_le_sub_right le _))
  rw [cap, Nat.add_sub_cancel_left, Nat.mul_div_cancel _ h.positive]
  rfl

theorem release_represents (h : Represents s history paid) (forward : s.through ≤ t) :
    Represents (release s t) history (paid + preview s t) := by
  obtain ⟨_, bound, edge⟩ := expiryBoundary h forward
  have total := preview_total h forward
  have cap := vested_bound (t := t) h
  have balance := h.outstanding
  have available : preview s t ≤ s.outstanding := by omega
  refine ⟨h.positive, h.lastFit, bound, ?_, h.sorted, h.indexBound, h.sentinel, ?_, h.existsEntry,
    h.rate, h.weight, ?_, ?_, total⟩
  · by_cases zero : expiryId s t = 0
    · exact Or.inl zero
    · exact Or.inr ((edge _ (by omega) bound).mpr le_rfl)
  · intro f mem
    obtain ⟨a, b, c, e⟩ := h.entry f mem
    exact ⟨a, b, c.trans forward, e⟩
  · simp [release, h.cursor, Nat.add_mul, Nat.add_assoc]
  · change s.outstanding - preview s t + (paid + preview s t) = _
    omega

theorem funding_represents (h : Represents s history paid) (endFit : s.through + s.duration < 2^48)
    (amount : Nat) :
    Represents (addStream s amount)
      (history ++ [⟨nextId s, ⟨s.through, amount⟩⟩]) paid := by
  let id := nextId s
  let deposit : Deposit := ⟨id, ⟨s.through, amount⟩⟩
  let post := addStream s amount
  have lasts : s.last ≤ id ∧ id ≤ s.last + 1 := by unfold id nextId; split <;> omega
  have nonzero : 0 < id := by
    unfold id nextId
    split
    · rename_i same
      by_contra zero
      have empty : s.last = 0 := by omega
      rw [empty, ends, h.sentinel] at same
      simp at same
      have := h.positive
      omega
    · omega
  have previous (i : Nat) (ne : i ≠ id) : post.records i = s.records i := by
    simp [post, addStream, ← show id = nextId s from rfl, ne]
  have written : post.records id =
      ⟨s.through + s.duration, (s.records s.last).rate + amount,
        (s.records s.last).weight + amount * (s.through + s.duration)⟩ := by
    simp [post, addStream, id]
  have sameEnd (bound : id ≤ s.last) : ends s id = s.through + s.duration := by
    by_cases same : ends s s.last = s.through + s.duration
    · simp [id, nextId, same]
    · simp [id, nextId, same] at bound
  have oldEnd (i : Nat) (bound : i ≤ s.last) : ends post i = ends s i := by
    by_cases eq : i = id
    · subst i
      rw [ends, written]
      exact (sameEnd bound).symm
    · exact congrArg Record.endAt (previous i eq)
  have oldCap (i : Nat) (pos : 0 < i) (bound : i ≤ s.last) :
      ends s i ≤ s.through + s.duration := by
    obtain ⟨f, mem, rfl⟩ := h.existsEntry i pos bound
    rw [(h.entry f mem).2.2.2]
    exact Nat.add_le_add_right (h.entry f mem).2.2.1 _
  have finalIndex : id ≤ s.through + s.duration := by
    by_cases same : ends s s.last = s.through + s.duration
    · simpa [id, nextId, same] using h.indexBound s.last le_rfl
    · have before : ends s s.last < s.through + s.duration := by
        by_cases empty : s.last = 0
        · rw [empty, ends, h.sentinel]
          exact Nat.lt_of_lt_of_le h.positive (Nat.le_add_left _ _)
        · exact Nat.lt_of_le_of_ne (oldCap _ (by omega) le_rfl) same
      have index := h.indexBound s.last le_rfl
      simp only [id, nextId, ite_eq_right same]
      omega
  have fit : id < 2^48 := finalIndex.trans_lt endFit
  have prefixLast : fundedPrefix history id = streams history := by
    unfold fundedPrefix
    rw [List.filter_eq_self.mpr]
    intro f mem
    exact decide_eq_true ((h.entry f mem).2.1.trans lasts.1)
  have prefixWrite : fundedPrefix (history ++ [deposit]) id = streams history ++ [deposit.stream] := by
    rw [← prefixLast]
    simp [fundedPrefix, streams, deposit]
  have prefixOld (i : Nat) (below : i < id) : fundedPrefix (history ++ [deposit]) i = fundedPrefix history i := by
    simp [fundedPrefix, streams, deposit, Nat.not_le_of_lt below]
  have allStreams : streams (history ++ [deposit]) = streams history ++ [deposit.stream] := by
    simp [streams]
  change Represents post (history ++ [deposit]) paid
  refine ⟨h.positive, fit, h.settledBound.trans lasts.1, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · rw [show post.settled = s.settled from rfl, oldEnd _ h.settledBound]
    exact h.settledEnd
  · intro i j pos order bound
    change j ≤ id at bound
    by_cases eq : j = id
    · subst j
      by_cases lastEq : i = id
      · subst i; exact le_rfl
      · rw [oldEnd i (by omega), show ends post id = _ from congrArg Record.endAt written]
        exact oldCap i pos (by omega)
    · have oldBound : j ≤ s.last := by omega
      rw [oldEnd i (order.trans oldBound), oldEnd j oldBound]
      exact h.sorted i j pos order oldBound
  · intro i bound
    change i ≤ id at bound
    by_cases eq : i = id
    · subst i
      rw [show ends post id = _ from congrArg Record.endAt written]
      exact finalIndex
    · have oldBound : i ≤ s.last := by omega
      rw [oldEnd i oldBound]
      exact h.indexBound i oldBound
  · rw [previous 0 (by omega), h.sentinel]
  · intro f mem
    rcases List.mem_append.mp mem with old | new
    · obtain ⟨pos, bound, time, eq⟩ := h.entry f old
      exact ⟨pos, bound.trans lasts.1, time, (oldEnd _ bound).trans eq⟩
    · simp only [List.mem_singleton] at new
      subst f
      exact ⟨nonzero, le_rfl, le_rfl, congrArg Record.endAt written⟩
  · intro i pos bound
    change i ≤ id at bound
    by_cases eq : i = id
    · exact ⟨deposit, by simp, eq.symm⟩
    · obtain ⟨f, mem, fid⟩ := h.existsEntry i pos (by omega)
      exact ⟨f, List.mem_append_left _ mem, fid⟩
  · intro i bound
    change i ≤ id at bound
    by_cases eq : i = id
    · subst i
      rw [written, prefixWrite, h.rate _ le_rfl, fullPrefix h]
      simp [totalRate, deposit]
    · rw [previous i eq, prefixOld i (by omega)]
      exact h.rate _ (by omega)
  · intro i bound
    change i ≤ id at bound
    by_cases eq : i = id
    · subst i
      rw [written, prefixWrite, h.weight _ le_rfl, fullPrefix h]
      simp [weightedEnds, deposit, post, addStream]
    · rw [previous i eq, prefixOld i (by omega)]
      exact h.weight _ (by omega)
  · rw [allStreams]
    change s.cursor + amount * s.through =
      baseline (streams history ++ [deposit.stream]) + paid * s.duration
    simp [baseline, deposit, h.cursor]
    omega
  · rw [allStreams]
    have before := h.outstanding
    change s.outstanding + amount + paid = _
    simp [totalRate, deposit] at before ⊢
    omega
  · rw [h.paid]
    unfold vested
    rw [allStreams]
    simp [integral, baseline, deposit, post, addStream, Nat.add_sub_add_right]

/-- A ready clone and its chronological successful funding and checkpoint calls. -/
inductive Reachable : State → List Deposit → Nat → Prop
  | start (positive : 0 < duration) (timeFit : time < 2^48) (durationFit : duration < 2^48) :
      Reachable (genesis duration time) [] 0
  | fund (prior : Reachable s history paid) (wall : wallTime = s.through)
      (endFit : s.through + s.duration < 2^48)
      (nonzero : 0 < amount) (cap : s.outstanding + amount < 2^128) :
      Reachable (addStream s amount) (history ++ [⟨nextId s, ⟨s.through, amount⟩⟩]) paid
  | pay (prior : Reachable s history paid) (forward : s.through ≤ t)
      (wall : t ≤ wallTime) (fit : t < 2^48) :
      Reachable (release s t) history (paid + preview s t)

theorem reachable_represents (trace : Reachable s history paid) : Represents s history paid := by
  induction trace with
  | start positive => exact initialized positive
  | fund _ _ endFit _ _ ih => exact funding_represents ih endFit _
  | pay _ forward _ _ ih => exact release_represents ih forward

/-- Lifetime rates fit even when previously vested budget has been reused. Each
strictly advancing release can pay at most one outstanding budget. -/
theorem reachable_widths (trace : Reachable s history paid) :
    s.through < 2^48 ∧ s.duration < 2^48 ∧ s.outstanding < 2^128 ∧
      paid ≤ s.through * 2^128 := by
  induction trace with
  | start _ timeFit durationFit => exact ⟨timeFit, durationFit, by change 0 < 2^128; decide, Nat.zero_le _⟩
  | fund _ _ _ _ cap ih => exact ⟨ih.1, ih.2.1, cap, ih.2.2.2⟩
  | @pay state history paid t wallTime prior forward _ fit ih =>
    have h := reachable_represents prior
    have earned := preview_total h forward
    have cap := vested_bound (t := t) h
    have balance := h.outstanding
    have payout : preview state t ≤ state.outstanding := by omega
    refine ⟨fit, ih.2.1, lt_of_le_of_lt (Nat.sub_le _ _) ih.2.2.1, ?_⟩
    change paid + preview state t ≤ t * 2^128
    rcases Nat.eq_or_lt_of_le forward with eq | lt
    · rw [← eq, ← h.paid] at earned
      rw [← eq, earned]
      exact ih.2.2.2
    · have extra := Nat.mul_le_mul_right (2^128) (show state.through + 1 ≤ t by omega)
      rw [Nat.add_mul, Nat.one_mul] at extra
      exact (Nat.add_le_add ih.2.2.2 (payout.trans ih.2.2.1.le)).trans extra

theorem lifetimeRateFits (trace : Reachable s history paid) :
    totalRate (streams history) < 2^176 := by
  obtain ⟨clock, _, cap, paidBound⟩ := reachable_widths trace
  have h := reachable_represents trace
  have bound := Nat.mul_le_mul_right (2^128) (show s.through + 1 ≤ 2^48 by omega)
  rw [Nat.add_mul, Nat.one_mul] at bound
  rw [← h.outstanding]
  calc
    _ < 2^128 + s.through * 2^128 := Nat.add_lt_add_of_lt_of_le cap paidBound
    _ ≤ 2^176 := by rw [Nat.add_comm]; exact bound

theorem integralFits (trace : Reachable s history paid) (fit : t < 2^48) :
    integral s.duration t (streams history) < 2^224 := by
  have bound (ss : List Stream) : integral s.duration t ss ≤ totalRate ss * t := by
    induction ss with
    | nil => simp [integral, totalRate]
    | cons x xs ih =>
      change x.budget * min t (x.fundedAt + s.duration) + integral s.duration t xs ≤
        (x.budget + totalRate xs) * t
      rw [Nat.add_mul]
      exact Nat.add_le_add (Nat.mul_le_mul_left _ (min_le_left _ _)) ih
  refine (bound _).trans_lt ?_
  have rate := lifetimeRateFits trace
  calc
    _ ≤ totalRate (streams history) * 2^48 := Nat.mul_le_mul_left _ fit.le
    _ < 2^176 * 2^48 := Nat.mul_lt_mul_of_pos_right rate (by decide)
    _ = _ := by decide

/-- The arithmetic used for an admissible preview or release stays in range.
The sum also bounds the release's nonnegative product term. -/
theorem checkedReleaseBounds (trace : Reachable s history paid) (forward : s.through ≤ t)
    (fit : t < 2^48) :
    (s.records (expiryId s t)).rate ≤ (s.records s.last).rate ∧
      s.cursor ≤ numerator s t (expiryId s t) ∧ preview s t ≤ s.outstanding ∧
      (release s t).cursor ≤ numerator s t (expiryId s t) ∧
      numerator s t (expiryId s t) < 2^224 := by
  have h := reachable_represents trace
  have total := preview_total h forward
  have cap := vested_bound (t := t) h
  have balance := h.outstanding
  have cursor := cursor_le_integral h forward
  rw [numerator_eq h forward]
  have index := (expiryBoundary h forward).2.1
  refine ⟨?_, cursor, by omega, ?_, integralFits trace fit⟩
  · rw [h.rate _ index, h.rate _ le_rfl, fullPrefix h]
    exact prefixRateBound _ _
  · have floor := Nat.div_mul_le_self (integral s.duration t (streams history) - s.cursor) s.duration
    simp only [release, preview, numerator_eq h forward]
    omega

theorem checkpoint_represents (h : Represents s history paid) (forward : s.through ≤ t) :
    Represents (checkpoint s t).1 history (paid + (checkpoint s t).2) ∧
    (checkpoint s t).1.through = t := by
  unfold checkpoint
  split
  · exact ⟨release_represents h forward, rfl⟩
  · have eq : s.through = t := by omega
    exact ⟨by simpa using h, eq⟩

def run (s : State) : List Nat → State × Nat
  | [] => (s, 0)
  | t :: ts =>
    let step := checkpoint s t
    let tail := run step.1 ts
    (tail.1, step.2 + tail.2)

inductive Schedule : Nat → List Nat → Nat → Prop
  | done : Schedule t [] t
  | step (forward : start ≤ t) (fit : t < 2^48) (tail : Schedule t ts stop) :
    Schedule start (t :: ts) stop

theorem Schedule.forward (schedule : Schedule start times stop) : start ≤ stop := by
  induction schedule with
  | done => exact le_rfl
  | step before _ _ ih => exact before.trans ih

/-- The arithmetic checks along the actual checkpoint state sequence. -/
def SafeSchedule (s : State) : List Nat → Prop
  | [] => True
  | t :: ts => (s.through < t → ((s.records (expiryId s t)).rate ≤ (s.records s.last).rate ∧
      s.cursor ≤ numerator s t (expiryId s t) ∧ preview s t ≤ s.outstanding ∧
      (release s t).cursor ≤ numerator s t (expiryId s t) ∧
      numerator s t (expiryId s t) < 2^224)) ∧
      SafeSchedule (checkpoint s t).1 ts

theorem run_reachable (schedule : Schedule start times stop)
    (trace : Reachable s history paid) (clock : s.through = start) :
    SafeSchedule s times ∧ Reachable (run s times).1 history (paid + (run s times).2) := by
  induction schedule generalizing s paid with
  | done => exact ⟨True.intro, by simpa [run] using trace⟩
  | @step startTime nextTime rest endTime forward fit _ ih =>
    have le : s.through ≤ nextTime := clock ▸ forward
    have next : Reachable (checkpoint s nextTime).1 history (paid + (checkpoint s nextTime).2) := by
      unfold checkpoint
      split
      · exact Reachable.pay trace le (Nat.le_refl _) fit
      · simpa using trace
    have time := (checkpoint_represents (reachable_represents trace) le).2
    obtain ⟨safe, final⟩ := ih next time
    exact ⟨⟨fun _ => checkedReleaseBounds trace le fit, safe⟩, by
      simpa only [run, Nat.add_assoc] using final⟩

theorem run_represents (schedule : Schedule start times stop)
    (h : Represents s history paid) (clock : s.through = start) :
    Represents (run s times).1 history (paid + (run s times).2) ∧
      (run s times).1.through = stop := by
  induction schedule generalizing s paid with
  | done => exact ⟨by simpa [run] using h, clock⟩
  | step forward _ _ ih =>
    obtain ⟨next, time⟩ := checkpoint_represents h (clock ▸ forward)
    obtain ⟨final, stopTime⟩ := ih next time
    exact ⟨by simpa only [run, Nat.add_assoc] using final, stopTime⟩

/-- An arbitrary finite subdivision releases exactly the direct interval quote. -/
theorem checkpointFrequency (trace : Reachable s history paid)
    (schedule : Schedule s.through times stop) :
    (run s times).2 = preview s stop := by
  have h := reachable_represents trace
  have forward := schedule.forward
  obtain ⟨final, time⟩ := run_represents schedule h rfl
  have duration : ∀ (state : State) (ts : List Nat), (run state ts).1.duration = state.duration := by
    intro state ts
    induction ts generalizing state with
    | nil => rfl
    | cons t ts ih =>
      rw [run, ih]
      unfold checkpoint
      split <;> rfl
  have eq := final.paid
  unfold vested at eq
  rw [duration, time] at eq
  exact Nat.add_left_cancel (eq.trans (preview_total h forward).symm)

theorem subdivisionsAgree (trace : Reachable s history paid)
    (first : Schedule s.through a stop) (second : Schedule s.through b stop) :
    (run s a).2 = (run s b).2 :=
  (checkpointFrequency trace first).trans (checkpointFrequency trace second).symm

/-- Remainder is retained in the cursor difference for every admissible release. -/
theorem retainedRemainder (h : Represents s history paid) (forward : s.through ≤ t) :
    integral s.duration t (streams history) - (release s t).cursor =
      (integral s.duration t (streams history) - s.cursor) % s.duration := by
  simp only [release, preview, numerator_eq h forward]
  rw [← Nat.sub_sub, Nat.mul_comm, ← Nat.mod_def]

/-- At or after the last stored expiry, every deposited unit is released and outstanding is zero. -/
theorem fullVesting (trace : Reachable s history paid)
    (schedule : Schedule s.through times stop)
    (lastExpiry : ends s s.last ≤ stop) :
    paid + (run s times).2 = totalRate (streams history) ∧
      (run s times).1.outstanding = 0 := by
  obtain ⟨h, time⟩ := run_represents schedule (reachable_represents trace) rfl
  have initial := reachable_represents trace
  have endsAll : ∀ f ∈ streams history, f.fundedAt + s.duration ≤ stop := by
    intro f mem
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp mem
    obtain ⟨pos, bound, _, eq⟩ := initial.entry x hx
    rw [← eq]
    exact (initial.sorted _ _ pos bound le_rfl).trans lastExpiry
  rw [checkpointFrequency trace schedule]
  have forward := schedule.forward
  have total := preview_total initial forward
  unfold vested at total
  rw [expired _ _ _ endsAll, Nat.add_sub_cancel_left, Nat.mul_div_cancel _ initial.positive] at total
  have balance := h.outstanding
  rw [checkpointFrequency trace schedule, total] at balance
  exact ⟨total, Nat.add_right_cancel (balance.trans (Nat.zero_add _).symm)⟩

/-! ### Two schedules

The contract keeps a purchase-fee and a resolution-fee schedule. Each has its own
duration, records, cursor and outstanding budget, and both share `releasedThrough`.
Funding writes one schedule. A release or checkpoint advances both to the same time
and pays the sum of their quotes. Each component is the single-schedule machine above. -/

structure Pair where
  purchase : State
  resolution : State

namespace Pair

def genesis (purchaseDuration resolutionDuration timestamp : Nat) : Pair :=
  ⟨Current.genesis purchaseDuration timestamp, Current.genesis resolutionDuration timestamp⟩

/-- `releasedThrough`; both components carry it. -/
def through (p : Pair) := p.purchase.through

def preview (p : Pair) (t : Nat) := Current.preview p.purchase t + Current.preview p.resolution t

def release (p : Pair) (t : Nat) : Pair :=
  ⟨Current.release p.purchase t, Current.release p.resolution t⟩

def checkpoint (p : Pair) (wall : Nat) : Pair × Nat :=
  if p.through < wall then (p.release wall, p.preview wall) else (p, 0)

def run (p : Pair) : List Nat → Pair × Nat
  | [] => (p, 0)
  | t :: ts =>
    let step := p.checkpoint t
    let tail := run step.1 ts
    (tail.1, step.2 + tail.2)

end Pair

/-- A ready clone and its successful funding of either schedule and releases. -/
inductive PairReachable : Pair → List Deposit → Nat → List Deposit → Nat → Prop
  | start (purchasePositive : 0 < dp) (resolutionPositive : 0 < dr) (timeFit : time < 2^48)
      (purchaseFit : dp < 2^48) (resolutionFit : dr < 2^48) :
      PairReachable (Pair.genesis dp dr time) [] 0 [] 0
  | fundPurchase (prior : PairReachable p hp pp hr pr) (wall : wallTime = p.through)
      (endFit : p.through + p.purchase.duration < 2^48)
      (nonzero : 0 < amount) (cap : p.purchase.outstanding + amount < 2^128) :
      PairReachable ⟨addStream p.purchase amount, p.resolution⟩
        (hp ++ [⟨nextId p.purchase, ⟨p.purchase.through, amount⟩⟩]) pp hr pr
  | fundResolution (prior : PairReachable p hp pp hr pr) (wall : wallTime = p.through)
      (endFit : p.through + p.resolution.duration < 2^48)
      (nonzero : 0 < amount) (cap : p.resolution.outstanding + amount < 2^128) :
      PairReachable ⟨p.purchase, addStream p.resolution amount⟩ hp pp
        (hr ++ [⟨nextId p.resolution, ⟨p.resolution.through, amount⟩⟩]) pr
  | pay (prior : PairReachable p hp pp hr pr) (forward : p.through ≤ t)
      (wall : t ≤ wallTime) (fit : t < 2^48) :
      PairReachable (p.release t) hp (pp + Current.preview p.purchase t)
        hr (pr + Current.preview p.resolution t)

/-- Each schedule follows the single-schedule machine and both share the release clock. -/
theorem pair_components (trace : PairReachable p hp pp hr pr) :
    Reachable p.purchase hp pp ∧ Reachable p.resolution hr pr ∧
      p.resolution.through = p.purchase.through := by
  induction trace with
  | start purchasePositive resolutionPositive timeFit purchaseFit resolutionFit =>
    exact ⟨Reachable.start purchasePositive timeFit purchaseFit,
      Reachable.start resolutionPositive timeFit resolutionFit, rfl⟩
  | fundPurchase _ wall endFit nonzero cap ih =>
    exact ⟨Reachable.fund ih.1 wall endFit nonzero cap, ih.2.1, ih.2.2⟩
  | fundResolution _ wall endFit nonzero cap ih =>
    have clock := ih.2.2
    exact ⟨ih.1, Reachable.fund ih.2.1 (wall.trans clock.symm) (by rw [clock]; exact endFit) nonzero cap, clock⟩
  | pay _ forward wall fit ih =>
    exact ⟨Reachable.pay ih.1 forward wall fit, Reachable.pay ih.2.1 (by rw [ih.2.2]; exact forward) wall fit, rfl⟩

/-- A run of the pair is the two schedules' runs over the same times, paying their sum. -/
theorem pair_run {p : Pair} (clock : p.resolution.through = p.purchase.through) (times : List Nat) :
    p.run times = (⟨(run p.purchase times).1, (run p.resolution times).1⟩,
      (run p.purchase times).2 + (run p.resolution times).2) := by
  induction times generalizing p with
  | nil => rfl
  | cons t ts ih =>
    by_cases lt : p.purchase.through < t
    · have lt' : p.resolution.through < t := clock ▸ lt
      have tail := ih (p := p.release t) rfl
      simp only [Pair.run, Pair.checkpoint, Pair.through, lt, ite_true, run, checkpoint, lt'] at tail ⊢
      rw [tail]
      simp only [Pair.preview, Pair.release, Prod.mk.injEq, true_and]
      omega
    · have lt' : ¬ p.resolution.through < t := clock ▸ lt
      have tail := ih (p := p) clock
      simp only [Pair.run, Pair.checkpoint, Pair.through, lt, ite_false, run, checkpoint, lt'] at tail ⊢
      rw [tail]
      simp

/-- Any finite subdivision of the shared clock releases exactly the direct quote of both schedules. -/
theorem pairCheckpointFrequency (trace : PairReachable p hp pp hr pr)
    (schedule : Schedule p.through times stop) :
    (p.run times).2 = p.preview stop := by
  obtain ⟨purchase, resolution, clock⟩ := pair_components trace
  have resolutionSchedule : Schedule p.resolution.through times stop := by
    rw [clock]; exact schedule
  rw [pair_run clock, Pair.preview, checkpointFrequency purchase schedule,
    checkpointFrequency resolution resolutionSchedule]

theorem pairSubdivisionsAgree (trace : PairReachable p hp pp hr pr)
    (first : Schedule p.through a stop) (second : Schedule p.through b stop) :
    (p.run a).2 = (p.run b).2 :=
  (pairCheckpointFrequency trace first).trans (pairCheckpointFrequency trace second).symm

/-- Every admissible release of both schedules stays within the checked arithmetic. -/
theorem pairCheckedReleaseBounds (trace : PairReachable p hp pp hr pr) (forward : p.through ≤ t)
    (fit : t < 2^48) :
    let s := p.purchase
    let r := p.resolution
    ((s.records (expiryId s t)).rate ≤ (s.records s.last).rate ∧
      s.cursor ≤ numerator s t (expiryId s t) ∧ Current.preview s t ≤ s.outstanding ∧
      (Current.release s t).cursor ≤ numerator s t (expiryId s t) ∧
      numerator s t (expiryId s t) < 2^224) ∧
    ((r.records (expiryId r t)).rate ≤ (r.records r.last).rate ∧
      r.cursor ≤ numerator r t (expiryId r t) ∧ Current.preview r t ≤ r.outstanding ∧
      (Current.release r t).cursor ≤ numerator r t (expiryId r t) ∧
      numerator r t (expiryId r t) < 2^224) := by
  obtain ⟨purchase, resolution, clock⟩ := pair_components trace
  exact ⟨checkedReleaseBounds purchase forward fit,
    checkedReleaseBounds resolution (by rw [clock]; exact forward) fit⟩

/-- Remainders of both schedules stay in their cursors at every admissible release. -/
theorem pairRetainedRemainder (trace : PairReachable p hp pp hr pr) (forward : p.through ≤ t) :
    integral p.purchase.duration t (streams hp) - (Current.release p.purchase t).cursor =
      (integral p.purchase.duration t (streams hp) - p.purchase.cursor) % p.purchase.duration ∧
    integral p.resolution.duration t (streams hr) - (Current.release p.resolution t).cursor =
      (integral p.resolution.duration t (streams hr) - p.resolution.cursor) %
        p.resolution.duration := by
  obtain ⟨purchase, resolution, clock⟩ := pair_components trace
  exact ⟨retainedRemainder (reachable_represents purchase) forward,
    retainedRemainder (reachable_represents resolution) (by rw [clock]; exact forward)⟩

/-- At or after both schedules' last stored expiries, every deposit of either kind has
vested and both outstanding budgets are zero. -/
theorem pairFullVesting (trace : PairReachable p hp pp hr pr)
    (schedule : Schedule p.through times stop)
    (purchaseExpiry : ends p.purchase p.purchase.last ≤ stop)
    (resolutionExpiry : ends p.resolution p.resolution.last ≤ stop) :
    pp + pr + (p.run times).2 = totalRate (streams hp) + totalRate (streams hr) ∧
      (p.run times).1.purchase.outstanding = 0 ∧ (p.run times).1.resolution.outstanding = 0 := by
  obtain ⟨purchase, resolution, clock⟩ := pair_components trace
  have resolutionSchedule : Schedule p.resolution.through times stop := by
    rw [clock]; exact schedule
  obtain ⟨paidP, zeroP⟩ := fullVesting purchase schedule purchaseExpiry
  obtain ⟨paidR, zeroR⟩ := fullVesting resolution resolutionSchedule resolutionExpiry
  rw [pair_run clock]
  exact ⟨by simp only; omega, zeroP, zeroR⟩

end Inv08.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv08.Current.reachable_represents, ``Inv08.Current.expiryBoundary,
    ``Inv08.Current.midpointFits, ``Inv08.Current.selected_eq_search, ``Inv08.Current.checkedReleaseBounds,
    ``Inv08.Current.run_reachable, ``Inv08.Current.subdivisionsAgree, ``Inv08.Current.retainedRemainder, ``Inv08.Current.fullVesting,
    ``Inv08.Current.pair_components, ``Inv08.Current.pair_run, ``Inv08.Current.pairCheckpointFrequency,
    ``Inv08.Current.pairSubdivisionsAgree, ``Inv08.Current.pairCheckedReleaseBounds,
    ``Inv08.Current.pairRetainedRemainder, ``Inv08.Current.pairFullVesting] do
    for dependency in ← collectAxioms name do
      unless allowed.contains dependency do
        throwError "Unexpected INV-08 dependency {dependency} in {name}"
    logInfo m!"Audited {name}"
