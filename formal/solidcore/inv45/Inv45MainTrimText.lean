import Inv45MainTrim
import Inv45PadWidth

namespace Inv45.MainFormat
open Decimal

def padded (width fraction : Nat) := Pad.Width.paddedWidth width (Decimal.decimal fraction)

/-- The current numeric trim followed by its reduced-width padding gives
exactly the previous mathematical byte specification, for every nonzero fraction. -/
theorem trimMatches (width fraction : Nat) (nz : 0<fraction) (fit : fraction<10^width) :
    let (w,f) := MainTrim.trim width fraction
    0<w ∧ 0<f ∧ f<10^w ∧ f%10≠0 ∧ padded w f=Text.strip (padded width fraction) := by
  induction fraction using Nat.strong_induction_on generalizing width with
  | ind fraction ih =>
      cases width with
      | zero => simp at fit;omega
      | succ w =>
          by_cases last : fraction%10=0
          · rw [MainTrim.trim,ite_eq_left last]
            have positive : 0<fraction/10 := by omega
            have nextFit : fraction/10<10^w :=
              (Nat.div_lt_iff_lt_mul (by decide)).mpr (by simpa only [Nat.pow_succ] using fit)
            have tail := ih _ (Nat.div_lt_self nz (by decide)) w positive nextFit
            have digits : reversed fraction=48::reversed (fraction/10) := by
              rw [reversed]
              simp [nz.ne',last]
            have stripStep : Text.strip (padded (w+1) fraction)=Text.strip (padded w (fraction/10)) := by
              simp [Text.strip,padded,Pad.Width.paddedWidth,decimal,nz.ne',positive.ne',digits]
            rw [stripStep]
            exact tail
          · rw [MainTrim.trim,ite_eq_right last]
            simp only
            have digits : reversed fraction=(48+fraction%10)::reversed (fraction/10) := by
              rw [reversed]
              simp [nz.ne']
            have unchanged : Text.strip (padded (w+1) fraction)=padded (w+1) fraction := by
              have nonzero : ¬ (48+fraction%10==48)=true := by simp [last]
              simp [Text.strip,padded,Pad.Width.paddedWidth,decimal,nz.ne',digits,nonzero]
            exact ⟨by omega,nz,fit,last,unchanged.symm⟩

#print axioms trimMatches
end Inv45.MainFormat
