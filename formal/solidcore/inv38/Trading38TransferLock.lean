import Trading38PublicTransfer
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
/-- An ordinary complete public transfer cannot reduce the physical locked LP balance.
    Supply preservation and the existing minimum follow from physical readback. -/
theorem publicLock (s : State) (A : Nat → Prop) (b : Balances) (src dst val self : Nat)
    (sv : src<2^160) (dv : dst<2^160) (sn : src≠0) (dn : dst≠0) (ordinary : src≠lock)
    (S : A src) (D : A dst) (L : A lock) (sep : Separation A) (book : Books A s b)
    (enough : val≤balance src b) (fit : total b<R) (locked : minimum≤s.loadSlot (balanceSlot lock)) :
    ∃ post, TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (callContext src self) s [.word dst,.word val] =
      some (.returned post [.word 1]) ∧ Books A post (move src dst val b) ∧
      s.loadSlot (balanceSlot lock)≤post.loadSlot (balanceSlot lock) ∧
      minimum≤post.loadSlot (balanceSlot lock) ∧ post.loadSlot 2=s.loadSlot 2 := by
  obtain ⟨post,called,books⟩ := publicTransfer s A b src dst val self sv dv sn dn S D sep book enough fit
  have monotone := transferLock src dst val b (fun h => False.elim (ordinary h))
  have lockBefore := book.balances lock L
  have lockAfter := books.balances lock L
  refine ⟨post,called,books,?_,?_,?_⟩
  · simpa only [lockBefore,lockAfter] using monotone
  · exact Nat.le_trans locked (by simpa only [lockBefore,lockAfter] using monotone)
  · rw [books.issued,book.issued,movePreserves src dst val b enough]
end Trading38.Transfer
