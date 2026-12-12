import Clearing
import StorageRows

namespace Inv18.Clearing

open Inv51 Inv51.Storage FixedPrefix Inv18.Book.StorageRows Inv18.OrdinalPrices
open Inv54.BidPrefix (Represents rootId)

theorem represented_catalogue {base : MappingBase} {memory : Memory} {s : Auction}
    (history : Inv54.Extension Inv54.genesis s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (cap inventory floor higher : Nat) (raised : floor ≤ higher) :
    let fill := Inv54.funded cap inventory floor s.root 0
    let feasible := PrefixFeasible s.root.erase.weight cap inventory floor
      (selectedMinimum s.root.erase.entries)
    feasible fill ∧ (∀ j, feasible j → j ≤ fill) ∧
      Inv54.funded cap inventory higher s.root 0 ≤ fill := by
  obtain ⟨reachable, positive⟩ := admission_facts history
  have rows := represented_rows reachable represented positive (Nat.le_refl s.root.height)
  obtain ⟨_, t, root, _⟩ := reachable_invariant reachable
  have encoded : encode s.root.erase = s.root := by rw [root, (encoded_metadata t).1]
  simpa only [encoded] using catalogue s.root.erase rows (Inv51.catalogue reachable).2.1
    cap inventory floor higher raised

end Inv18.Clearing

#print axioms Inv18.Clearing.represented_catalogue
