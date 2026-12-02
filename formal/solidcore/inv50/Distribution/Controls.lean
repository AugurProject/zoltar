import Accounting

namespace Inv50.Distribution
open Inv22.IndexFees

private def twoOwners : Roots := [.branch (.leaf 1 1 0) (.leaf 2 1 0) 0]

-- A lazy root tag can combine the two sources before rounding at the owner.
example :
    preview (postAll (fun _ => true) twoOwners (checkpointCredits [1] 1 0)) 1 = 1 ∧
    preview (postAll (fun _ => true) twoOwners (checkpointCredits [0] 1 0)) 1 = 0 ∧
    preview (postAll (fun _ => true) twoOwners (checkpointCredits [1] 0 0)) 1 = 0 := by
  decide

-- The initial eligible / total floor is separate for each credit entry.
example :
    stored (postAll (· == 2) twoOwners (checkpointCredits [1] 1 0)) = 0 ∧
    stored (postAll (· == 2) twoOwners (checkpointCredits [0] 1 1)) = 1 := by
  decide

-- Two scaled cash charges can share a remainder and cross a raw boundary.
example :
    let start : BookCash := ⟨2, 2 * scale, 0, 0⟩
    let first := (start.accrue (scale / 2)).collect
    let second := (first.1.accrue (scale / 2)).collect
    first.2 = 0 ∧ first.1.carry = scale / 2 ∧ second.2 = 1 ∧ second.1.carry = 0 := by
  decide

-- At equal assigned floors the stored fee increment is zero, even for
-- a positive raw credit. The other raw unit goes to the unassigned queue.
example :
    assigned (· == 2) twoOwners 1 = 0 ∧ unassigned (· == 2) twoOwners 1 = 1 := by
  decide

end Inv50.Distribution
