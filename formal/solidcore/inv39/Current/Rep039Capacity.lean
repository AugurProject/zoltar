import Rep039MintSelector
import Rep039BurnSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Capacity
open Inv39

def unused (s : State) := s.loadSlot theoretical.slot-s.loadSlot circulating.slot

theorem mintArithmetic (cap issued amount : Nat) : cap-(issued+amount)=(cap-issued)-amount := by omega

theorem burnArithmetic (cap issued amount : Nat) (solvent : issued≤cap) (enough : amount≤issued) :
    (cap-amount)-(issued-amount)=cap-issued := by omega

/-- The actual public mint consumes exactly its argument from initial unused capacity. -/
theorem mint (s : State) (A : Nat → Prop) (b : Balances) (sender self account amount : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : account<2^160) (nonzero : account≠0) (seen : A account) (sep : SlotSeparation A) (book : Books A s b)
    (allowed : total b+amount≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    ∃ post,TypeCheck.CheckedContract.callTargetWithContext? 50000 Rep039.Mint.model (.selector Rep039.Mint.selector)
        (Rep039.Mint.callContext sender self) s [.word account,.word amount]=some (.returned post []) ∧
      Books A post (setBalance account (balance account b+amount) b) ∧
      unused post=unused s-amount ∧ amount≤unused s ∧ post.loadSlot circulating.slot≤post.loadSlot theoretical.slot := by
  obtain ⟨post,actual,books,cap,issued⟩ := Rep039.Mint.publicSelector s A b sender self account amount senderFit authorized valid nonzero seen sep book allowed fit
  refine ⟨post,actual,books,?_,?_,?_⟩
  · simp only [unused,cap,issued,mintArithmetic]
  · unfold unused
    rw [book.issued]
    omega
  · rw [cap,issued,book.issued]
    exact allowed

/-- The actual public burn preserves unused capacity while reducing both physical supplies. -/
theorem burn (s : State) (A : Nat → Prop) (b : Balances) (sender self account amount : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : account<2^160) (nonzero : account≠0) (seen : A account) (sep : SlotSeparation A) (book : Books A s b)
    (enough : amount≤balance account b) (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    ∃ post,TypeCheck.CheckedContract.callTargetWithContext? 50000 Rep039.Burn.model (.selector Rep039.Burn.selector)
        (Rep039.Burn.callContext sender self) s [.word account,.word amount]=some (.returned post []) ∧
      Books A post (setBalance account (balance account b-amount) b) ∧ unused post=unused s ∧
      post.loadSlot circulating.slot≤post.loadSlot theoretical.slot := by
  obtain ⟨post,actual,books,cap,issued⟩ := Rep039.Burn.publicSelector s A b sender self account amount senderFit authorized valid nonzero seen sep book enough solvent fit
  have covered := le_trans enough (balanceLE account b)
  refine ⟨post,actual,books,?_,?_⟩
  · unfold unused
    rw [cap,issued,book.issued]
    exact burnArithmetic _ _ _ solvent covered
  · rw [cap,issued,book.issued]
    exact Nat.sub_le_sub_right solvent amount
end Rep039.Capacity
