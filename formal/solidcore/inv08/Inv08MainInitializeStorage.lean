import Inv08MainCheckpointProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview

def durationState (state : State) (base duration : Nat) := state.storeSlot (memberSlot base 0)
  (wordReplaceBitRange 0 48 (state.loadSlot (memberSlot base 0)) duration)
def initializedState (state : State) (purchase resolution tm : Nat) :=
  (durationState (durationState state 1 purchase) 5 resolution).storeFieldWord throughField tm

theorem writeDuration (c : Context) (r : Runtime) (base duration : Nat) (fit : duration<2^48) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 0]).write c r (.word duration)=
      .ok {r with state:=durationState r.state base duration} := by
  simpa only [Nat.reduceMul,durationState] using
    MainRelease.writePacked c r base 0 0 0 6 duration (lt_trans fit (by decide)) (resolveDuration c r base)

theorem durationHeader (s : State) (base duration : Nat) (fit : duration<2^48) :
    durationAt (durationState s base duration) base=duration ∧
    latestAt (durationState s base duration) base=latestAt s base ∧
    settledAt (durationState s base duration) base=settledAt s base := by
  let raw := s.loadSlot (memberSlot base 0)
  obtain ⟨digits,seen⟩ := Packed.represent raw
  let bounded : Fin Packed.B := ⟨duration,fit⟩
  let updated := {digits with a:=bounded}
  have write := Packed.setThrough raw digits seen bounded
  have stored : (durationState s base duration).loadSlot (memberSlot base 0)=updated.pack := by
    change (s.storeSlot (memberSlot base 0) (wordReplaceBitRange 0 48 raw duration)).loadSlot (memberSlot base 0)=_
    rw [slotAfter,ite_eq_left rfl]
    exact write
  have before (offset : Nat) : wordBitRange offset 48 raw=wordBitRange offset 48 digits.pack := by
    simp only [wordBitRange,seen,show Shared.norm digits.pack=digits.pack from Nat.mod_eq_of_lt (Packed.fits _)]
  have old := Packed.readDigits digits
  have after := Packed.readDigits updated
  refine ⟨?_,?_,?_⟩
  · change wordBitRange 0 48 ((durationState s base duration).loadSlot (memberSlot base 0))=duration
    rw [stored]
    exact after.1
  · change wordBitRange 48 48 ((durationState s base duration).loadSlot (memberSlot base 0))=wordBitRange 48 48 raw
    rw [stored,before 48]
    exact after.2.1.trans old.2.1.symm
  · change wordBitRange 96 48 ((durationState s base duration).loadSlot (memberSlot base 0))=wordBitRange 96 48 raw
    rw [stored,before 96]
    exact after.2.2.1.trans old.2.2.1.symm

end Inv08.MainInitialize
