import ReservationHistory

namespace Inv09.ReservationHistory

open PositionStorage ReadyRead ServiceFrame Service Mutation

theorem read_prefix {s points fuel cursor acc value} (rep : Represents s points)
    (bound : cursor ≤ capacity) (read : readPrefix (bucket s) fuel cursor acc = some value) :
    (value : Int) = acc + pointPrefix points cursor := by
  induction fuel generalizing cursor acc with
  | zero => simp [readPrefix] at read
  | succ fuel ih =>
    by_cases zero : cursor = 0
    · subst cursor
      simpa [readPrefix, pointPrefix] using congrArg (fun x : Nat => (x : Int))
        (Option.some.inj (by simpa [readPrefix] using read : some acc = some value).symm)
    · have lt := down_lt (Nat.pos_of_ne_zero zero)
      cases add : Word.add acc (bucket s cursor) with
      | none => simp [readPrefix, zero, add] at read
      | some next =>
        have tail : readPrefix (bucket s) fuel (down cursor) next = some value := by
          simpa [readPrefix, zero, add, down] using read
        have result := ih (Nat.le_trans (Nat.le_of_lt lt) bound) tail
        have sum := rep.sums cursor bound
        have := Word.add_value add
        omega

/-- The extra fuel unit checks the terminal zero without reading a bucket. -/
theorem read_fuel {values : Nat → Nat} {fuel cursor acc value}
    (read : readPrefix values fuel cursor acc = some value) :
    readSteps cursor < fuel := by
  induction fuel generalizing cursor acc with
  | zero => simp [readPrefix] at read
  | succ fuel ih =>
    by_cases zero : cursor = 0
    · subst cursor
      rw [readSteps.eq_def]
      simp
    · cases add : Word.add acc (values cursor) with
      | none => simp [readPrefix, zero, add] at read
      | some next =>
        have tail : readPrefix values fuel (down cursor) next = some value := by
          simpa [readPrefix, zero, add, down] using read
        have := ih tail
        have := readSteps_down (Nat.pos_of_ne_zero zero)
        omega

theorem ahead_steps {s points id} (history : History s points) :
    readSteps (order s id - 1) ≤ 64 :=
  readSteps_bound (Nat.lt_of_le_of_lt (Nat.sub_le _ _) (history.represented.range id))

private theorem prefix_mono (points : Points) {lo hi : Nat} (ordered : lo ≤ hi) :
    pointPrefix points lo ≤ pointPrefix points hi := by
  induction ordered with
  | refl => exact Int.le_refl _
  | step _ ih => rw [pointPrefix]; omega

theorem prefix_bound {s points cursor} (history : History s points) (bound : cursor ≤ capacity)
    (word : bucket s capacity < Word.limit) :
    pointPrefix points cursor < (Word.limit : Int) := by
  have root : down capacity = 0 := by
    unfold down
    rw [Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_self _
  have total := history.represented.sums capacity (Nat.le_refl _)
  rw [root, pointPrefix] at total
  have smaller := prefix_mono points bound
  omega

theorem read_executes {s points} {fuel cursor acc : Nat} (rep : Represents s points)
    (bound : cursor ≤ capacity) (enough : readSteps cursor < fuel)
    (fits : (acc : Int) + pointPrefix points cursor < (Word.limit : Int)) :
    ∃ value, readPrefix (bucket s) fuel cursor acc = some value := by
  induction fuel generalizing cursor acc with
  | zero => omega
  | succ fuel ih =>
    by_cases zero : cursor = 0
    · exact ⟨acc, by simp [readPrefix, zero]⟩
    · have positive := Nat.pos_of_ne_zero zero
      have step := readSteps_down positive
      have dec := down_lt positive
      have sum := rep.sums cursor bound
      have nonnegative := prefix_mono points (Nat.zero_le (down cursor))
      change 0 ≤ pointPrefix points (down cursor) at nonnegative
      have fitsStep : acc + bucket s cursor < Word.limit := by omega
      obtain ⟨value, read⟩ := ih (cursor := down cursor) (acc := acc + bucket s cursor)
        (by omega) (by omega) (by omega)
      exact ⟨value, by simpa [readPrefix, zero, Word.add, fitsStep, down] using read⟩

theorem ahead_executes {s points id} (history : History s points)
    (word : bucket s capacity < Word.limit) :
    ∃ value, queuedAhead (order s id) (bucket s) 65 = some value := by
  unfold queuedAhead
  split
  · exact ⟨0, rfl⟩
  · have bound := Nat.le_trans (Nat.sub_le (order s id) 1)
      (Nat.le_of_lt (history.represented.range id))
    apply read_executes history.represented bound (Nat.lt_succ_of_le (ahead_steps (id := id) history))
    simpa using prefix_bound history bound word

/-- Evaluating two prefixes on the same store and subtracting gives the diagnostic range (lo, hi]. -/
theorem read_range {s points lo hi leftFuel rightFuel left right value}
    (history : History s points) (ordered : lo ≤ hi) (bound : hi ≤ capacity)
    (lowRead : readPrefix (bucket s) leftFuel lo 0 = some left)
    (highRead : readPrefix (bucket s) rightFuel hi 0 = some right)
    (subtract : Word.sub right left = some value) :
    (value : Int) = pointPrefix points hi - pointPrefix points lo := by
  have l := read_prefix history.represented (Nat.le_trans ordered bound) lowRead
  have r := read_prefix history.represented bound highRead
  have sub := Word.sub_value subtract
  omega

theorem range_executes {s points lo hi} (history : History s points) (ordered : lo ≤ hi)
    (bound : hi < capacity) (word : bucket s capacity < Word.limit) :
    ∃ left right value, readPrefix (bucket s) 65 lo 0 = some left ∧
      readPrefix (bucket s) 65 hi 0 = some right ∧ Word.sub right left = some value := by
  have lower := Nat.lt_of_le_of_lt ordered bound
  have loFits := prefix_bound history (Nat.le_of_lt lower) word
  have hiFits := prefix_bound history (Nat.le_of_lt bound) word
  obtain ⟨left, leftRead⟩ := read_executes (acc := 0) history.represented (Nat.le_of_lt lower)
    (Nat.lt_succ_of_le (readSteps_bound lower)) (by simpa using loFits)
  obtain ⟨right, rightRead⟩ := read_executes (acc := 0) history.represented (Nat.le_of_lt bound)
    (Nat.lt_succ_of_le (readSteps_bound bound)) (by simpa using hiFits)
  have l := read_prefix history.represented (Nat.le_of_lt lower) leftRead
  have r := read_prefix history.represented (Nat.le_of_lt bound) rightRead
  have mono := prefix_mono points ordered
  have le : left ≤ right := by omega
  exact ⟨left, right, right - left, leftRead, rightRead, by simp [Word.sub, le]⟩

theorem read_point {s points id leftFuel rightFuel left right value}
    (history : History s points) (assigned : 0 < order s id)
    (lowRead : readPrefix (bucket s) leftFuel (order s id - 1) 0 = some left)
    (highRead : readPrefix (bucket s) rightFuel (order s id) 0 = some right)
    (subtract : Word.sub right left = some value) :
    value = reservation s id := by
  have rep := history.represented
  have range := read_range history (Nat.sub_le _ _) (Nat.le_of_lt (rep.range id))
    lowRead highRead subtract
  have point : reservation s id = points (order s id) := by
    simpa [Nat.ne_of_gt assigned] using rep.point id
  have step : pointPrefix points (order s id) =
      pointPrefix points (order s id - 1) + points (order s id) := by
    cases h : order s id with
    | zero => omega
    | succ n => rfl
  omega

theorem ahead_read {s points id fuel ahead} (history : History s points)
    (read : queuedAhead (order s id) (bucket s) fuel = some ahead) :
    (ahead : Int) = pointPrefix points (order s id - 1) := by
  unfold queuedAhead at read
  split at read
  · rename_i missing
    simp [missing, pointPrefix, ← Option.some.inj read]
  · have bound := Nat.le_trans (Nat.sub_le (order s id) 1)
      (Nat.le_of_lt (history.represented.range id))
    simpa using read_prefix history.represented bound read

theorem request_history {s id target reduction points}
    (pre middle insert : SideWrites (nodeOf s id)) {updates}
    (history : History (requestEntry s id target pre middle insert) points)
    (checked : Sync (requestEntry s id target pre middle insert) id reduction updates) :
    History (request s id target pre middle (requestSync s id target reduction pre middle insert updates))
      (updated (requestEntry s id target pre middle insert) points id reduction) := by
  simp only [requestSync, request, side_append]
  exact history.sync checked

theorem retire_history {s id points final}
    (pre detach : SideWrites (nodeOf s id)) {updates}
    (history : History (retireEntry s id pre detach) points)
    (clear : Sync (retireEntry s id pre detach) id 0 updates)
    (suffix : Frame (sync (retireEntry s id pre detach) id 0 updates) final) :
    History final (updated (retireEntry s id pre detach) points id 0) :=
  (history.sync clear).frame suffix


/-- Diagnostic point value computed from adjacent prefixes on the committed store. The preview reads the earlier prefix via _queuedAhead. -/
structure PointRead (s : Store) (id value : Nat) where
  leftFuel : Nat
  rightFuel : Nat
  left : Nat
  right : Nat
  assigned : 0 < order s id
  lower : readPrefix (bucket s) leftFuel (order s id - 1) 0 = some left
  upper : readPrefix (bucket s) rightFuel (order s id) 0 = some right
  subtract : Word.sub right left = some value

theorem PointRead.value_eq {s points id value} (read : PointRead s id value)
    (history : History s points) : value = reservation s id :=
  read_point history read.assigned read.lower read.upper read.subtract

theorem request_readback {s : Store} (before : Cut s) {id price demand multiplier target : Nat}
    (pre middle insert : SideWrites (nodeOf s id))
    (updates : BucketUpdates) {reduction : Nat}
    (after : Cut (request s id target pre middle (requestSync s id target reduction pre middle insert updates)))
    {leaf : Leaf} {bypass : Option Tree} {old new : Nat}
    (detach : Detach (nodeOf s id) leaf before.roots.active bypass)
    (repairActive : RepairRoot bypass after.roots.active)
    (repairNext : RepairRoot
      (some (insertRoot before.snapshot.positionId {leaf with retainedCommitment := target}
        before.roots.next)) after.roots.next)
    (current : after.roots.current = before.roots.current)
    (strict : target < (liveAccount s id).2)
    (subtracted : Source.requestReduction
      (commitmentOf (requestEntry s id target pre middle insert)
        (nodeOf (requestEntry s id target pre middle insert) id)) target = some reduction)
    (oldRead : Catalogue.Query before.snapshot price true old)
    (newRead : Catalogue.Query after.snapshot price true new)
    {points value} (history : History (requestEntry s id target pre middle insert) points)
    (checked : Sync (requestEntry s id target pre middle insert) id reduction updates)
    (read : PointRead
      (request s id target pre middle (requestSync s id target reduction pre middle insert updates))
      id value) :
    value = leaf.commitment - target ∧
    after.snapshot.reservedReduction id = leaf.commitment - target ∧
    targetOf (request s id target pre middle (requestSync s id target reduction pre middle insert updates)) leaf.id = target ∧
    new + (if price ≤ leaf.price then after.snapshot.reservedReduction id else 0) = old := by
  have proven := request_committed (demand := demand) (multiplier := multiplier) before
    pre middle insert updates after detach repairActive repairNext current strict subtracted oldRead newRead
  have observed := read.value_eq (request_history pre middle insert history checked)
  exact ⟨observed.trans proven.1, proven⟩

theorem ready_full_readback {s : Store} (before : Cut s)
    {id price demand multiplier healthy ahead reduction actual : Nat}
    (pre detach post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (fullRetire s id pre detach post updates))
    (preview : Preview before id price demand healthy ahead reduction)
    (writers : Catalogue.Writers (trace before after id price demand multiplier))
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (zero : targetOf s (nodeOf s id) = 0)
    (finalRoots : after.roots = rest)
    (postFrame : PreservesReservation id post.val)
    (readAfter : Catalogue.Query after.snapshot price false actual)
    {beforePoints value}
    (history : History s beforePoints)
    (detachFrame : Frame s (retireEntry s id pre detach))
    (clear : Sync (retireEntry s id pre detach) id 0 updates)
    (suffix : Frame (sync (retireEntry s id pre detach) id 0 updates)
      (fullRetire s id pre detach post updates))
    (read : PointRead (fullRetire s id pre detach post updates) id value) :
    (ahead : Int) = pointPrefix beforePoints (order s id - 1) ∧ value = 0 ∧
    demand ≤ actual ∧
    healthy = eligibleSum price false (leaf :: rest.leaves) ∧
    ahead + (if price ≤ leaf.price then leaf.commitment else 0) ≤ spare healthy demand ∧
    after.snapshot.reservedReduction id = 0 := by
  have proven := ready_full_committed before pre detach post updates after preview writers
    removed zero finalRoots postFrame readAfter
  have observed := read.value_eq (retire_history pre detach (history.frame detachFrame) clear suffix)
  exact ⟨ahead_read history preview.readAhead, observed.trans proven.2.2.2, proven⟩

theorem ready_partial_readback {s : Store} (before : Cut s)
    {id accepted demand multiplier healthy ahead reduction newPrice : Nat}
    (pre middle post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (postFrame : PreservesReservation id post.val)
    (replacePre replaceMiddle replacePost : SideWrites (nodeOf (partialRetire s id pre middle post updates) id))
    (after : Cut (replace (partialRetire s id pre middle post updates) id newPrice
      replacePre replaceMiddle replacePost))
    (preview : Preview before id accepted demand healthy ahead reduction)
    {leaf rest interim detached bypass}
    (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (nonzero : leaf.retainedCommitment ≠ 0)
    (reinsert : ActiveInsertion before.snapshot.positionId (interimBoundary leaf) rest interim)
    (detach : Detach (nodeOf s id) (interimBoundary leaf) interim.active bypass)
    (repair : RepairRoot bypass detached.active)
    (current : detached.current = interim.current)
    (next : detached.next = interim.next)
    (reinsertPriced : ActiveInsertion before.snapshot.positionId
      (partialBoundary leaf newPrice) detached after.roots)
    (priced : let account := liveAccount (partialRetire s id pre middle post updates) id
      checkedBoundaryPrice account.1 account.2 multiplier = some newPrice)
    (writers : Catalogue.Writers (trace before after id accepted demand multiplier))
    (replacePreFrame : PreservesReservation id replacePre.val)
    (replaceMiddleFrame : PreservesReservation id replaceMiddle.val)
    (replacePostFrame : PreservesReservation id replacePost.val)
    {actual : Nat} (readAfter : Catalogue.Query after.snapshot accepted false actual)
    {beforePoints value}
    (history : History s beforePoints)
    (detachFrame : Frame s (retireEntry s id pre middle))
    (clear : Sync (retireEntry s id pre middle) id 0 updates)
    (suffix : Frame (sync (retireEntry s id pre middle) id 0 updates)
      (replace (partialRetire s id pre middle post updates) id newPrice
        replacePre replaceMiddle replacePost))
    (read : PointRead (replace (partialRetire s id pre middle post updates) id newPrice
        replacePre replaceMiddle replacePost) id value) :
    (ahead : Int) = pointPrefix beforePoints (order s id - 1) ∧ value = 0 ∧
    demand ≤ actual ∧
    healthy = eligibleSum accepted false (leaf :: rest.leaves) ∧
    ahead + (if accepted ≤ leaf.price then leaf.commitment - leaf.retainedCommitment else 0)
      ≤ spare healthy demand ∧
    after.snapshot.reservedReduction id = 0 ∧
    FinalTree leaf (repOf s leaf.id) multiplier rest.leaves after.roots.leaves ∧
    before.snapshot.positionId (nodeOf s id) = id := by
  have proven := ready_partial_committed before pre middle post updates postFrame
    replacePre replaceMiddle replacePost after preview removed nonzero reinsert detach repair current next
    reinsertPriced priced writers replacePreFrame replaceMiddleFrame replacePostFrame readAfter
  have observed := read.value_eq (retire_history pre middle (history.frame detachFrame) clear suffix)
  exact ⟨ahead_read history preview.readAhead, observed.trans proven.2.2.2.1, proven⟩

end Inv09.ReservationHistory
