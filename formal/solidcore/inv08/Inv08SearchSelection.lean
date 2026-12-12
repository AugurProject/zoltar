import Inv08Expired
namespace Inv08.Expiry
/-- Result of `_expired(tm)`: `last` if there is no record or the last record ended, `settled` if the first unsettled record has not ended, otherwise the binary search over the unsettled records. -/
def selected (ends : Nat → Nat) (tm settled last : Nat) :=
  if last=0 ∨ ends last≤tm then last
  else if tm<ends (settled+1) then settled
  else search ends tm 48 (settled+1) last

end Inv08.Expiry
