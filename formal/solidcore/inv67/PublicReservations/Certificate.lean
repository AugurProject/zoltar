import PublicReservations.Endpoint
import AggregatePrincipal.Aggregate

namespace Inv67.PublicReservations

open PublicRun Inv66
open AggregatePrincipal (removed remainder)

/-- Sufficient opening or cut conditions, all computed on the same pair of
    book snapshots as the actual token reads and committed call history. -/
inductive Coverage (o s : World) : Prop where
  | origin : OriginIndex.OpenHistory ⟨o.cash,o.weight,o.carry⟩ → Coverage o s
  | integral (k : Nat) : o.project.active.net = k * o.weight → Coverage o s
  | single : (removed o.project s.project).length ≤ 1 → Coverage o s
  | exact : (∀ u ∈ removed o.project s.project, u*o.project.active.net % o.weight = 0) → Coverage o s
  | remainders : (remainder o.project.active (removed o.project s.project) < o.weight ∨
      ((removed o.project s.project).sum < o.weight ∧
       remainder o.project.active (removed o.project s.project) < scale*o.weight)) → Coverage o s

theorem deposits_only {m o cs s value clock} (run : Prefix m o cs s) (empty : Opening o)
    (reads : Reads m s value clock) (coverage : Coverage o s) :
    payouts cs + observed s value ≤ deposits cs := by
  obtain ⟨_, _, costs, history⟩ := project run empty
  apply Nat.le_trans (Nat.add_le_add_left (endpoint run empty reads) _)
  have noShares := opening_zero empty
  cases coverage with
  | origin h => exact AggregatePrincipal.origin_opening history noShares h
  | integral k h => exact AggregatePrincipal.integral_opening history noShares k h
  | single h => exact AggregatePrincipal.single_cut history noShares h
  | exact h => exact AggregatePrincipal.exact_releases history noShares h
  | remainders h => exact AggregatePrincipal.deposits_of_remainder history noShares h

theorem allowance {m o cs s value clock} (run : Prefix m o cs s) (empty : Opening o)
    (reads : Reads m s value clock) : ∃ costs,
    Reservation.Run o.project (deposits cs) (payouts cs) costs s.project ∧
    payouts cs + observed s value ≤ deposits cs + (o.project.active.potential + costs) / scale := by
  obtain ⟨_, _, costs, history⟩ := project run empty
  exact ⟨costs, history, Nat.le_trans (Nat.add_le_add_left (endpoint run empty reads) _)
    (Reservation.finite_redemption_bound history)⟩

#print axioms deposits_only
#print axioms allowance

end Inv67.PublicReservations
