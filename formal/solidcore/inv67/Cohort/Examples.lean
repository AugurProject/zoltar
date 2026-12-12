import Cohort.History

namespace Inv67.Cohort

private def pending (id units : Nat) (deadline : Key) : Row :=
  ⟨⟨id, units, 1, 0⟩, deadline, false⟩

private def replace (s : State) (left right : List Row) (old new : Row) : State :=
  { s with rows := left ++ new :: right, read := fun key => s.read key - old.word key + new.word key }

private def freeze (s : State) (key : Key) : State :=
  { s with saved := s.read key, cutoff := if s.read key = s.saved then s.cutoff else key }

private def first := pending 1 (2^256 - 2) 3
private def second := pending 2 5 6
private def third := pending 3 7 6
private def removed : Row := { (pending 4 9 6) with explicitFrozen := true }

private def opening : State :=
  ⟨[pending 1 0 0, pending 2 0 0, pending 3 0 0, pending 4 0 0], fun _ => 0, 0, 0⟩
private def scheduledFirst := replace opening [] [pending 2 0 0, pending 3 0 0, pending 4 0 0] (pending 1 0 0) first
private def frozenFirst := freeze scheduledFirst 3
private def afterZeroFreeze := freeze frozenFirst 4
private def scheduledSecond := replace afterZeroFreeze [first] [pending 3 0 0, pending 4 0 0] (pending 2 0 0) (pending 2 4 7)
private def movedSecond := replace scheduledSecond [first] [pending 3 0 0, pending 4 0 0] (pending 2 4 7) second
private def scheduledThird := replace movedSecond [first, second] [pending 4 0 0] (pending 3 0 0) third
private def scheduledFourth := replace scheduledThird [first, second, third] [] (pending 4 0 0) (pending 4 9 6)
private def removedFourth := replace scheduledFourth [first, second, third] [] (pending 4 9 6) removed

private theorem history : Run removedFourth := by
  have opened : Run opening := .opening _ (by decide) (by simp [pending])
  have scheduled : Run scheduledFirst := .snoc opened
    (.write [] _ _ _ _ _ rfl rfl rfl (.inl rfl) (.inr (.inr (by decide))) (fun _ => rfl))
  have frozen : Run frozenFirst := .snoc scheduled (.freeze _ _ (by decide))
  have zeroFreeze : Run afterZeroFreeze := .snoc frozen (.freeze _ _ (by decide))
  have scheduledAgain : Run scheduledSecond := .snoc zeroFreeze
    (.write [first] _ _ _ _ _ rfl rfl rfl (.inl rfl) (.inr (.inr (by decide))) (fun _ => rfl))
  have moved : Run movedSecond := .snoc scheduledAgain
    (.write [first] _ _ _ _ _ rfl rfl rfl (.inr (by decide)) (.inr (.inr (by decide))) (fun _ => rfl))
  have shared : Run scheduledThird := .snoc moved
    (.write [first, second] _ _ _ _ _ rfl rfl rfl (.inl rfl) (.inr (.inr (by decide))) (fun _ => rfl))
  have beforeRemoval : Run scheduledFourth := .snoc shared
    (.write [first, second, third] _ _ _ _ _ rfl rfl rfl (.inl rfl)
      (.inr (.inr (by decide))) (fun _ => rfl))
  exact .snoc beforeRemoval
    (.write [first, second, third] _ _ _ _ _ rfl rfl rfl (.inr (by decide)) (.inl rfl) (fun _ => rfl))

-- The first frozen weight nearly fills the word. The later two distinct
-- questions share a deadline and wrap the prefix to ten.
theorem shared_deadline_wrap :
    afterZeroFreeze.cutoff = 3 ∧ removedFourth.read 5 = removedFourth.saved ∧ removedFourth.read 6 = 10 ∧
      (removedFourth.read 6 - removedFourth.saved).toNat = 12 := by
  refine ⟨by decide, by decide, by decide, ?_⟩
  exact history.prefix_delta (cutoff := 6) (by decide) (by decide)

#print axioms shared_deadline_wrap

end Inv67.Cohort
