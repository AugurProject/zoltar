import Trading38AuthScopes
open SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
def scalar : Ty → Bool | .address | .uint256 | .fixedBytes _ | .bool=>true | _=>false
theorem coerced (ty : Ty) (v out : Value) (supported : scalar ty) (ok : ty.coerceValue? v=some out) : Init.safeTemplate out := by
  cases v with
  | abiLazy tag inner =>
    simp only [Ty.coerceValue?] at ok
    cases got:ty.coerceValue? inner with
    | none => simp [got] at ok
    | some q => simp [got] at ok; subst out; exact coerced ty inner q supported got
  | _ =>
    cases ty <;> try contradiction
    all_goals simp only [Ty.coerceValue?] at ok
    all_goals first | cases ok; trivial | split at ok <;> first | contradiction | cases ok; trivial
termination_by sizeOf v
theorem defaultSafe (ty : Ty) (supported : scalar ty) : Init.safeTemplate ty.defaultValue := by
  cases ty <;> simp [Ty.defaultValue,Init.safeTemplate]
end Trading38.Auth
