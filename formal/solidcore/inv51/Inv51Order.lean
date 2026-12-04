import Inv51Rotations
namespace Inv51
/-- Bid order used by `_before`: lower price first, and equal prices by lower bid ID. -/
def before (ap ai bp bi : Nat) : Prop := ap<bp ∨ (ap=bp ∧ ai<bi)
theorem before_irrefl (p i : Nat) : ¬ before p i p i := by unfold before;omega
theorem before_trans (ap ai bp bi cp ci : Nat)
 (ab : before ap ai bp bi) (bc : before bp bi cp ci) : before ap ai cp ci := by
 unfold before at *
 omega
theorem before_total (ap ai bp bi : Nat) (distinct : ai≠bi) :
 before ap ai bp bi ∨ before bp bi ap ai := by
 unfold before
 omega
theorem equal_price_submission (p old fresh : Nat) (time : old<fresh) :
 before p old p fresh ∧ ¬ before p fresh p old := by
 unfold before
 omega
#print axioms before_trans
#print axioms before_total
#print axioms equal_price_submission
end Inv51
