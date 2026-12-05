import ServiceCompletion
namespace Inv09.RequestOwner
inductive Stage where
  | skipped | promoted | ready
  deriving DecidableEq
def dispatch (id timestamp expiry : Nat) (status : Service.Status) : Stage :=
  if id = 0 ∨ ¬ timestamp < expiry then .skipped
  else if status = .notRetiring then .skipped
  else if status ≠ .ready then .promoted
  else .ready
theorem dispatch_ready {id timestamp expiry status} (h : dispatch id timestamp expiry status = .ready) :
    status = .ready := by
  unfold dispatch at h
  split at h <;> simp_all
  split at h <;> simp_all
end Inv09.RequestOwner
