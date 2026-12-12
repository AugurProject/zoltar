import Committed

namespace Inv46Committed
open Inv46

abbrev Log := List (Nat × Book)

structure FeeWindow where
  fundedMode : Bool
  previousTime : Nat
  nextTime : Nat
  previousIntegral : Nat
  nextIntegral : Nat

def FeeWindow.charging (w : FeeWindow) : Prop :=
  w.fundedMode = true ∧ w.previousTime < w.nextTime

inductive Accrual (w : FeeWindow) : Book → Log → Book → Prop where
  | skipped (b : Book) (inactive : ¬ w.charging) : Accrual w b [(0, b)] b
  | charged (b : Book) (enabled : w.charging)
      (ordered : w.previousIntegral ≤ w.nextIntegral)
      (fits : w.nextIntegral - w.previousIntegral ≤ b.units)
      (netFits : b.carry ≤ b.cash * scale)
      (cashFits : feeEarned b (w.nextIntegral - w.previousIntegral) / scale ≤ b.cash) :
      Accrual w b [(w.nextIntegral - w.previousIntegral, charge b (w.nextIntegral - w.previousIntegral))]
        (charge b (w.nextIntegral - w.previousIntegral))

theorem Accrual.path {w : FeeWindow} {b c : Book} {xs : Log} (h : Accrual w b xs c) :
    Path b xs c := by
  cases h with
  | skipped => exact .next (.frame _) (.stop _)
  | charged _ _ fits net cash => exact .next (.fee _ _ fits net cash) (.stop _)

inductive Checkpoint : Book → Log → Book → Prop where
  | skipped (b : Book) : Checkpoint b [] b
  | current {w : FeeWindow} {b c : Book} {xs : Log} :
      Accrual w b xs c → Checkpoint b xs c
  | paused {w v : FeeWindow} {b c d : Book} {xs ys : Log} :
      Accrual w b xs c → Accrual v c ys d → Checkpoint b (xs ++ ys) d

theorem Checkpoint.path {b c : Book} {xs : Log} (h : Checkpoint b xs c) : Path b xs c := by
  cases h with
  | skipped => exact .stop _
  | current accrue => exact accrue.path
  | paused first second => exact first.path.append second.path

def word : Nat := 2 ^ 256

def matured (now minimum prefixValue previous : Nat) : Nat :=
  if now ≤ minimum then 0 else (prefixValue + word - previous) % word

inductive Freeze (mode : Bool) : Book → Log → Book → Nat → Prop where
  | run {w : FeeWindow} {b c : Book} {xs : Log} (accrue : Accrual w b xs c)
      (now minimum prefixValue previous : Nat)
      (prefixWord : prefixValue < word) (previousWord : previous < word)
      (amount : Nat) (computed : amount = matured now minimum prefixValue previous)
      (fits : amount ≤ c.units) :
      Freeze mode b (xs ++ [(amount, if amount = 0 then c else release c amount mode)])
        (if amount = 0 then c else release c amount mode) amount

theorem Freeze.path {mode : Bool} {b c : Book} {xs : Log} {reserved : Nat}
    (h : Freeze mode b xs c reserved) : Path b xs c := by
  cases h with
  | run accrue _ _ _ _ _ _ _ _ fits =>
    apply accrue.path.append
    split <;> rename_i zero
    · simp only [zero]; exact .next (.frame _) (.stop _)
    · exact .next (.released _ _ mode fits) (.stop _)

theorem Accrual.unchanged {w : FeeWindow} {b c : Book} {xs : Log}
    (h : Accrual w b xs c) (same : c.units = b.units) (normalized : b.carry < scale) :
    c = b := by
  have fixed := h.path.fixed same
  cases h with
  | skipped => rfl
  | charged =>
    have zero := (fixed _ (List.mem_cons_self ..)).1
    change _ - _ = 0 at zero
    rw [zero, charge_zero _ normalized]

theorem Checkpoint.unchanged {b c : Book} {xs : Log} (h : Checkpoint b xs c)
    (same : c.units = b.units) (normalized : b.carry < scale) : c = b := by
  cases h with
  | skipped => rfl
  | current accrue => exact accrue.unchanged same normalized
  | paused first second =>
    have := first.path.balance
    have := second.path.balance
    have mid := first.unchanged (by omega) normalized
    cases mid
    exact second.unchanged same normalized

theorem Freeze.unchanged {mode : Bool} {b c : Book} {xs : Log} {reserved : Nat}
    (h : Freeze mode b xs c reserved) (same : c.units = b.units) (normalized : b.carry < scale) :
    reserved = 0 ∧ c = b := by
  have fixed := h.path.fixed same
  cases h with
  | run accrue =>
    have zero := (fixed _ (List.mem_append_right _ (List.mem_cons_self ..))).1
    dsimp only at zero
    rw [ite_eq_left zero] at same
    exact ⟨zero, by rw [ite_eq_left zero]; exact accrue.unchanged same normalized⟩

-- Finality scheduling can charge only the clamped resolution weight. Its
-- _liveQuestion accrual precedes this operation, even when resolution is skipped.
def resolutionWeight (b : Book) (offered budget : Nat) (alreadyCharged : Bool) : Nat :=
  if offered ≠ 0 ∧ alreadyCharged = false ∧ b.requiredCash ≤ b.cash
  then min offered budget else 0

def matureQuestionWeight (now minimum deadline questionUnits : Nat) : Nat :=
  if deadline ≠ 0 ∧ deadline < now ∧ minimum < now then questionUnits else 0

theorem resolution_path (b : Book) (offered budget : Nat) (alreadyCharged : Bool)
    (unitsFit : resolutionWeight b offered budget alreadyCharged ≤ b.units)
    (netFits : b.carry ≤ b.cash * scale)
    (cashFits : feeEarned b (resolutionWeight b offered budget alreadyCharged) / scale ≤ b.cash) :
    let weight := resolutionWeight b offered budget alreadyCharged
    let after := if offered ≠ 0 ∧ alreadyCharged = false ∧ b.requiredCash ≤ b.cash
      then charge b weight else b
    Path b [(weight, after)] after := by
  dsimp only
  unfold resolutionWeight at *
  by_cases guard : offered ≠ 0 ∧ alreadyCharged = false ∧ b.requiredCash ≤ b.cash
  · simp only [ite_eq_left guard] at unitsFit cashFits ⊢
    exact .next (.fee _ _ unitsFit netFits cashFits) (.stop _)
  · simp only [ite_eq_right guard]
    exact .next (.frame _) (.stop _)

theorem finality_path (b : Book) (now minimum deadline questionUnits : Nat)
    (fits : matureQuestionWeight now minimum deadline questionUnits ≤ b.units) :
    let amount := matureQuestionWeight now minimum deadline questionUnits
    let after := if amount = 0 then b else release b amount true
    Path b [(amount, after)] after := by
  dsimp only
  split <;> rename_i zero
  · rw [zero]; exact .next (.frame _) (.stop _)
  · exact .next (.released _ _ true fits) (.stop _)

inductive Route : Book → Log → Book → Prop where
  | sealed {b c d : Book} {xs ys : Log} {reserved : Nat} :
      Checkpoint b xs c → Freeze false c ys d reserved → Route b (xs ++ ys) d
  | repair {b c d e : Book} {pre frozen afterFrozen post : Log} {reserved : Nat}
      (cursor : ChildFunding.Cursor) (maximum : Nat)
      (before : Checkpoint b pre c)
      (freeze : Freeze true c frozen d reserved)
      (recheck : Checkpoint d afterFrozen cursor.book)
      (skip : reserved = 0 → d = cursor.book ∧ afterFrozen = [])
      (under : ChildFunding.runoff cursor.store cursor.id)
      (cap : ChildFunding.deficit cursor.store cursor.id ≤ maximum)
      (after : Checkpoint cursor.repair.book post e) :
      Route b (pre ++ (frozen ++ (afterFrozen ++ ((0, cursor.repair.book) :: post)))) e
  | child (cursor : ChildFunding.Cursor) (parent auction : Nat)
      (fresh : ChildFunding.UntouchedCarry cursor.store)
      (cap : parent + auction ≤ ChildFunding.requiredForkCash cursor.store cursor.id) :
      Route cursor.book [(0, (cursor.child parent auction).book)]
        (cursor.child parent auction).book
  | other {b c : Book} {weight : Nat} : Op b weight c → Route b [(weight, c)] c

theorem Route.path {b c : Book} {xs : Log} (route : Route b xs c) : Path b xs c := by
  cases route with
  | sealed checkpoint freeze => exact checkpoint.path.append freeze.path
  | repair _ _ before freeze recheck _ under cap after =>
    exact before.path.append (freeze.path.append (recheck.path.append (.next (.repair _ _ under cap) after.path)))
  | child _ _ _ fresh cap => exact .next (.child _ _ _ fresh cap) (.stop _)
  | other op => exact .next op (.stop _)

theorem seal_unchanged {b c d : Book} {xs ys : Log} {reserved : Nat}
    (checkpoint : Checkpoint b xs c) (freeze : Freeze false c ys d reserved)
    (same : d.units = b.units) (normalized : b.carry < scale) :
    reserved = 0 ∧ d = b := by
  have := checkpoint.path.balance
  have := freeze.path.balance
  have mid := checkpoint.unchanged (by omega) normalized
  cases mid
  exact freeze.unchanged same normalized

theorem seal_then_child {b c : Book} {xs ys : Log} {reserved parent auction : Nat}
    {source : ChildFunding.Cursor}
    (checkpoint : Checkpoint b xs c) (freeze : Freeze false c ys source.book reserved)
    (same : source.book.units = b.units)
    (valid : b.valid) (under : b.runoff)
    (fresh : ChildFunding.UntouchedCarry source.store) :
    reserved = 0 ∧ (source.child parent auction).book.target = b.target ∧
    (source.child parent auction).book.requiredCash = b.requiredCash ∧
    (source.child parent auction).book.cash = parent + auction := by
  obtain ⟨zero, sealed⟩ := seal_unchanged checkpoint freeze same
    ((runoff_carry_zero valid under) ▸ scale_pos)
  rw [child_book _ _ _ fresh, sealed]
  obtain ⟨_, required, target, _⟩ := runoff_fork valid under (parent + auction)
  exact ⟨zero, target, required, rfl⟩

theorem repair_unit_eq {b c d read written e : Book} {pre frozen check post : Log}
    (first : Path b pre c) (freeze : Path c frozen d) (recheck : Path d check read)
    (after : Path written post e) (write : written.units = read.units) (same : e.units = b.units) :
    c.units = b.units ∧ d.units = c.units ∧ e.units = written.units := by
  have := first.balance
  have := freeze.balance
  have := recheck.balance
  have := after.balance
  exact ⟨by omega, by omega, by omega⟩

theorem repair_same_units {b c d read written e : Book} {pre frozen check post : Log}
    {reserved : Nat}
    (before : Checkpoint b pre c)
    (freeze : Freeze true c frozen d reserved)
    (after : Checkpoint written post e)
    (noRecheck : reserved = 0 → d = read)
    (recheck : Checkpoint d check read)
    (writeUnits : written.units = read.units)
    (same : e.units = b.units) (normalized : b.carry < scale) :
    reserved = 0 ∧ read = b ∧ e.units = written.units := by
  obtain ⟨firstSame, freezeSame, postSame⟩ :=
    repair_unit_eq before.path freeze.path recheck.path after.path writeUnits same
  have mid := before.unchanged firstSame normalized
  have midNormalized : c.carry < scale :=
    Nat.lt_of_le_of_lt (Nat.le_of_eq (congrArg Book.carry mid)) normalized
  obtain ⟨zero, frozenEq⟩ := freeze.unchanged freezeSame midNormalized
  exact ⟨zero, (noRecheck zero).symm.trans (frozenEq.trans mid), postSame⟩

theorem repair_post {cursor : ChildFunding.Cursor} {e : Book} {post : Log}
    (after : Checkpoint cursor.repair.book post e)
    (same : e.units = cursor.repair.book.units)
    (normalized : cursor.book.carry < scale)
    (under : ChildFunding.runoff cursor.store cursor.id) :
    e = cursor.repair.book ∧ e.cash = cursor.book.requiredCash := by
  have endEq := after.unchanged same normalized
  exact ⟨endEq, (congrArg Book.cash endEq).trans (ChildFunding.repair_exact _ _ under).1⟩

inductive Execution : Book → Log → Book → Prop where
  | stop (b : Book) : Execution b [] b
  | next {b c d : Book} {xs ys : Log} :
      Route b xs c → Execution c ys d → Execution b (xs ++ ys) d

theorem Execution.path {b c : Book} {xs : Log} (execution : Execution b xs c) : Path b xs c := by
  induction execution with
  | stop => exact .stop _
  | next route _ ih => exact route.path.append ih

theorem Path.last_mem {b c : Book} {xs : Log} (path : Path b xs c) :
    c ∈ b :: xs.map Prod.snd := by
  induction path with
  | stop => simp
  | next _ _ ih => exact List.mem_cons_of_mem _ ih

theorem committed_catalogue {b c : Book} {xs : Log}
    (reach : Reachable b) (live : 0 < b.units) (under : b.runoff)
    (execution : Execution b xs c) (same : c.units = b.units) :
    (∀ entry ∈ xs, entry.1 = 0) ∧
    Reads b.units b.requiredCash c ∧
    ∀ state ∈ b :: xs.map Prod.snd, Reads b.units b.requiredCash state := by
  obtain ⟨debits, reads⟩ := same_liabilities (reachable_valid reach) live under execution.path same
  exact ⟨debits, reads c execution.path.last_mem, reads⟩

#print axioms seal_then_child
#print axioms repair_same_units
#print axioms repair_post
#print axioms committed_catalogue

end Inv46Committed
