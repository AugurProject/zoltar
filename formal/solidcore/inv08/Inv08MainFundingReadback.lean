import Inv08MainHistoryProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

/-- Generic low-field readback; independent of the historical five-field record model. -/
theorem bitReadback (w cur v : Nat) (pos : 0 < w) (fits : v < 2^w) (within : w≤256) :
    wordBitRange 0 w (Shared.norm (wordReplaceBitRange 0 w cur (Shared.norm v))) = v := by
  have divides : 2^w ∣ R := Nat.pow_dvd_pow 2 within
  have word : v<R := lt_of_lt_of_le fits (Nat.pow_le_pow_right (by decide) within)
  have nv : Shared.norm v = v := Nat.mod_eq_of_lt word
  have n := Nat.mod_add_div (Shared.norm cur) (2^w)
  have diff : Shared.norm cur - Shared.norm cur % (2^w) = 2^w * (Shared.norm cur / 2^w) := by
    exact (congrArg (fun x => x - Shared.norm cur % (2^w)) n.symm).trans (Nat.add_sub_cancel_left _ _)
  simp only [wordBitRange,wordReplaceBitRange,show (w == 0) = false by simp [Nat.ne_of_gt pos],
    Bool.false_eq_true,ite_false,Nat.pow_zero,Nat.div_one,Nat.mul_one,nv,Nat.mod_eq_of_lt fits,diff]
  unfold Shared.norm
  change ((((((2^w * (cur%R/2^w) + v)%R)%R)%R)%(2^w))%R) = v
  simp [Nat.mod_mod_of_dvd _ divides,Nat.mul_add_mod_self_left,Nat.mod_eq_of_lt fits,Nat.mod_eq_of_lt word]


def memberAt (state : State) (slot field : Nat) :=
  wordBitRange 0 (if field=0 then 48 else 256) (state.loadSlot (memberSlot slot field))

theorem memberAfter (state : State) (slot field value : Nat)
    (fit : value<2^(if field=0 then 48 else 256)) :
    memberAt (MainFunding.storeMember state slot field value) slot field=value := by
  unfold memberAt MainFunding.storeMember
  rw [slotAfter,ite_eq_left rfl]
  exact bitReadback _ _ value (by split <;> decide) fit (by split <;> decide)

theorem memberOutside (state : State) (slot field value query : Nat)
    (apart : Shared.norm (memberSlot slot field)≠Shared.norm query) :
    (MainFunding.storeMember state slot field value).loadSlot query=state.loadSlot query := by
  unfold MainFunding.storeMember
  rw [slotAfter,ite_eq_right apart]

theorem installOutside (state : State) (slot : Nat) (record : MainFunding.Record) (query : Nat)
    (apart : ∀ field,field<3 → Shared.norm (memberSlot slot field)≠Shared.norm query) :
    (MainFunding.install state slot record).loadSlot query=state.loadSlot query := by
  unfold MainFunding.install
  rw [memberOutside _ slot 2 _ query (apart 2 (by decide)),
    memberOutside _ slot 1 _ query (apart 1 (by decide)),
    memberOutside _ slot 0 _ query (apart 0 (by decide))]

theorem installReadback (state : State) (slot : Nat) (record : MainFunding.Record)
    (endFit : record.ending<2^48) (rateFit : record.rate<R) (weightFit : record.weight<R) :
    memberAt (MainFunding.install state slot record) slot 0=record.ending ∧
    memberAt (MainFunding.install state slot record) slot 1=record.rate ∧
    memberAt (MainFunding.install state slot record) slot 2=record.weight := by
  have different (a b : Nat) (af : a<3) (bf : b<3) (ne : a≠b) :
      Shared.norm (memberSlot slot a)≠Shared.norm (memberSlot slot b) :=
    MainRelease.slotsDistinct slot a b (lt_trans af (by decide)) (lt_trans bf (by decide)) ne
  refine ⟨?_,?_,?_⟩
  · unfold MainFunding.install memberAt
    rw [memberOutside _ slot 2 _ _ (different 2 0 (by decide) (by decide) (by decide)),
      memberOutside _ slot 1 _ _ (different 1 0 (by decide) (by decide) (by decide))]
    exact memberAfter state slot 0 _ endFit
  · unfold MainFunding.install memberAt
    rw [memberOutside _ slot 2 _ _ (different 2 1 (by decide) (by decide) (by decide))]
    exact memberAfter _ slot 1 _ rateFit
  · exact memberAfter _ slot 2 _ weightFit

end Inv08.MainHistory
