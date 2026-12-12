import Uni03GenesisHistory
import Uni02ForkSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

theorem forkDeniedAfterHistory {initial s : State} {amounts : List Nat} (H : History initial s amounts)
    (time : Nat) (F : initial.loadSlot 2<R) (B : initial.loadSlot 6<R)
    (clock : wordBitRange 0 256 (initial.loadSlot (Uni02.universeSlot 0))=time) (positive : 0<time)
    (c : Context) (question maximum : Nat) (fields : c.storageFields=model.core.context.storageFields)
    (Q : question<R) (M : maximum<R) :
    ∃ err,TypeCheck.CheckedContract.callTargetWithContext? 5000 Uni04.model (.selector Uni02.selector) c s
      [.word 0,.word question,.word maximum]=some (.reverted s err) := by
  have facts := historyPrefix H time F B clock
  apply Uni02.publicForkSelectorDeniedAnyValue c s 0 question maximum fields (by decide) Q M
  change 0<wordBitRange 0 256 (s.loadSlot (Uni02.universeSlot 0))
  rw [facts.clock]
  exact positive

theorem zeroValueForkDeniedAfterHistory {initial s : State} {amounts : List Nat} (H : History initial s amounts)
    (time : Nat) (F : initial.loadSlot 2<R) (B : initial.loadSlot 6<R)
    (clock : wordBitRange 0 256 (initial.loadSlot (Uni02.universeSlot 0))=time) (positive : 0<time)
    (c : Context) (question maximum : Nat) (fields : c.storageFields=model.core.context.storageFields)
    (noValue : c.value=0) (Q : question<R) (M : maximum<R) :
    TypeCheck.CheckedContract.callTargetWithContext? 5000 Uni04.model (.selector Uni02.selector) c s
      [.word 0,.word question,.word maximum]=some (.reverted s (.error "Universe already forked")) := by
  have facts := historyPrefix H time F B clock
  apply Uni02.publicForkSelectorDenied c s 0 question maximum fields noValue (by decide) Q M
  change 0<wordBitRange 0 256 (s.loadSlot (Uni02.universeSlot 0))
  rw [facts.clock]
  exact positive

#print axioms forkDeniedAfterHistory
end Uni03.Genesis
