import Trading38AuthScopes
open SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
theorem justDeclared (r : Runtime) (k : String) (v : Value) : (r.declareLocal k v).lookupLocal? k=some v := by
  cases r with | mk s ls m n a b=>cases ls <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?]
theorem otherDeclared (r : Runtime) (k other : String) (v : Value) (diff : k≠other) :
    (r.declareLocal k v).lookupLocal? other=r.lookupLocal? other := by
  cases r with | mk s ls m n a b=>cases ls <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,diff]
end Trading38.Auth
