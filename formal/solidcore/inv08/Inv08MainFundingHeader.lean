import Inv08MainFundingSnapshot
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

private theorem rawDigit (word offset : Nat) :
    wordBitRange offset 48 word=(Shared.norm word/2^offset)%Packed.B := by
  change Shared.norm ((Shared.norm word/2^offset)%Packed.B)=_
  exact Nat.mod_eq_of_lt (lt_trans (Nat.mod_lt _ (by decide : 0<Packed.B)) (by decide : Packed.B<R))

theorem setLatest (word : Nat) (digits : Packed.Digits) (seen : Shared.norm word=digits.pack) (id : Fin Packed.B) :
    Packed.replace word 48 id=({digits with b:=id}).pack := by
  have small : Shared.norm id.val=id := Nat.mod_eq_of_lt (lt_trans id.isLt (by decide))
  have previous := (Packed.readDigits digits).2.1
  rw [rawDigit,show Shared.norm digits.pack=digits.pack from Nat.mod_eq_of_lt (Packed.fits digits)] at previous
  have updated : digits.pack-digits.b.val*2^48+id.val*2^48=({digits with b:=id}).pack := by
    unfold Packed.Digits.pack
    norm_num [Packed.B]
    omega
  have normal : Shared.norm ({digits with b:=id}).pack=({digits with b:=id}).pack := Nat.mod_eq_of_lt (Packed.fits _)
  simp only [Packed.replace,wordReplaceBitRange,show (48==0)=false by decide,Bool.false_eq_true,ite_false,
    seen,small,Nat.mod_eq_of_lt id.isLt,previous,updated,normal]

def countState (state : State) (base id : Nat) := state.storeSlot (memberSlot base 0)
  (wordReplaceBitRange 48 48 (state.loadSlot (memberSlot base 0)) id)

theorem countFields (state : State) (base id : Nat) (fit : id<2^48) :
    durationAt (countState state base id) base=durationAt state base ∧
    latestAt (countState state base id) base=id ∧
    settledAt (countState state base id) base=settledAt state base := by
  let raw := state.loadSlot (memberSlot base 0)
  obtain ⟨digits,seen⟩ := Packed.represent raw
  let bounded : Fin Packed.B := ⟨id,fit⟩
  let updated := {digits with b:=bounded}
  have write := setLatest raw digits seen bounded
  have stored : (countState state base id).loadSlot (memberSlot base 0)=updated.pack := by
    change (state.storeSlot (memberSlot base 0) (wordReplaceBitRange 48 48 raw id)).loadSlot (memberSlot base 0)=_
    rw [slotAfter,ite_eq_left rfl]
    exact write
  have before (offset : Nat) : wordBitRange offset 48 raw=wordBitRange offset 48 digits.pack := by
    simp only [wordBitRange,seen,show Shared.norm digits.pack=digits.pack from Nat.mod_eq_of_lt (Packed.fits _)]
  have old := Packed.readDigits digits
  have after := Packed.readDigits updated
  refine ⟨?_,?_,?_⟩
  · change wordBitRange 0 48 ((countState state base id).loadSlot (memberSlot base 0))=wordBitRange 0 48 raw
    rw [stored,before 0]
    exact after.1.trans old.1.symm
  · change wordBitRange 48 48 ((countState state base id).loadSlot (memberSlot base 0))=id
    rw [stored]
    exact after.2.1
  · change wordBitRange 96 48 ((countState state base id).loadSlot (memberSlot base 0))=wordBitRange 96 48 raw
    rw [stored,before 96]
    exact after.2.2.1.trans old.2.2.1.symm

theorem writeCount (c : Context) (r : Runtime) (base id : Nat) (fit : id<2^48) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 1]).write c r (.word id)=
      .ok {r with state:=countState r.state base id} := by
  simpa only [Nat.reduceMul,countState] using
    MainRelease.writePacked c r base 1 0 6 6 id (lt_trans fit (by decide)) (resolveLatest c r base)

end Inv08.MainFunding
