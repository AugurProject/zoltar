import Inv40Evaluation
namespace Uni03
abbrev haircut (threshold divisor : Nat) := threshold/divisor
def credit (threshold divisor : Nat) := threshold-haircut threshold divisor
def snapshot (supply threshold divisor : Nat) := supply-threshold+credit threshold divisor

theorem thresholdBound (supply divisor : Nat) (positive : 0<divisor) : Inv40.fork supply divisor≤supply := by
  apply (Inv40.fork_le supply divisor supply positive).mpr
  calc supply=supply*1 := (Nat.mul_one _).symm
       _≤supply*divisor := Nat.mul_le_mul_left _ positive

theorem thresholdZeroIff (supply divisor : Nat) (positive : 0<divisor) :
    Inv40.fork supply divisor=0 ↔ supply=0 := by
  simpa only [Nat.le_zero,Nat.zero_mul] using Inv40.fork_le supply divisor 0 positive

theorem haircutBound (threshold divisor : Nat) (minimum : 5≤divisor) : 5*haircut threshold divisor≤threshold := by
  calc 5*haircut threshold divisor≤divisor*haircut threshold divisor := Nat.mul_le_mul_right _ minimum
       _≤threshold := by simpa only [Nat.mul_comm] using Nat.div_mul_le_self threshold divisor

theorem conserved (threshold divisor : Nat) : credit threshold divisor+haircut threshold divisor=threshold := by
  exact Nat.sub_add_cancel (Nat.div_le_self ..)

theorem retainedFourFifths (threshold divisor : Nat) (minimum : 5≤divisor) :
    4*threshold≤5*credit threshold divisor := by
  have balance := conserved threshold divisor
  have bound := haircutBound threshold divisor minimum
  omega

theorem snapshotExact (supply threshold divisor : Nat) (enough : threshold≤supply) :
    snapshot supply threshold divisor=supply-haircut threshold divisor := by
  have bound := Nat.div_le_self threshold divisor
  unfold snapshot credit haircut
  omega

theorem creditFits (threshold divisor : Nat) (fit : threshold<Inv32Division.R) :
    credit threshold divisor<Inv32Division.R := lt_of_le_of_lt (Nat.sub_le ..) fit

theorem snapshotFits (supply threshold divisor : Nat) (fit : supply<Inv32Division.R) (enough : threshold≤supply) :
    snapshot supply threshold divisor<Inv32Division.R := by
  rw [snapshotExact supply threshold divisor enough]
  exact lt_of_le_of_lt (Nat.sub_le ..) fit
#print axioms retainedFourFifths
#print axioms snapshotExact
end Uni03
