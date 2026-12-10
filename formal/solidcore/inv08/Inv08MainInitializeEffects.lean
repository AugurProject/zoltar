import Inv08MainInitializeSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview

theorem durationOutside (state : State) (base duration slot : Nat)
    (apart : Shared.norm (memberSlot base 0)≠Shared.norm slot) :
    (durationState state base duration).loadSlot slot=state.loadSlot slot := by
  unfold durationState
  rw [slotAfter,ite_eq_right apart]

theorem clockOutside (state : State) (tm slot : Nat) (apart : Shared.norm 0≠Shared.norm slot) :
    (state.storeFieldWord throughField tm).loadSlot slot=state.loadSlot slot := by
  change (state.storeSlot 0 (wordReplaceBitRange 0 48 (state.loadSlot 0) tm)).loadSlot slot=_
  rw [slotAfter,ite_eq_right apart]

theorem initializedFields (state : State) (dp dr tm : Nat)
    (pf : dp<2^48) (rf : dr<2^48) (tf : tm<2^48) :
    durationAt (initializedState state dp dr tm) 1=dp ∧
    durationAt (initializedState state dp dr tm) 5=dr ∧
    throughAt (initializedState state dp dr tm)=tm := by
  let purchase := durationState state 1 dp
  let both := durationState purchase 5 dr
  have p := (clockOutside both tm 1 (by decide)).trans
    (durationOutside purchase 5 dr 1 (by decide))
  have r := clockOutside both tm 5 (by decide)
  refine ⟨?_,?_,?_⟩
  · exact (congrArg (wordBitRange 0 48) p).trans (durationHeader state 1 dp pf).1
  · exact (congrArg (wordBitRange 0 48) r).trans (durationHeader purchase 5 dr rf).1
  · change durationAt (durationState both 0 tm) 0=tm
    exact (durationHeader both 0 tm tf).1

theorem initializedNotFresh (state : State) (dp dr tm : Nat)
    (pf : dp<2^48) (rf : dr<2^48) (tf : tm<2^48) (positive : 0<dp) :
    durationAt (initializedState state dp dr tm) 1≠0 := by
  rw [(initializedFields state dp dr tm pf rf tf).1]
  exact Nat.ne_of_gt positive

end Inv08.MainInitialize
