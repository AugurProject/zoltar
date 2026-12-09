import Inv08AuthorityBytes
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.Release
/-- SolidCore rebases the self balance to the call environment on external entry. -/
def entryState (c : Context) (s : State) : State :=
  { s with
    selfBalance := Shared.addWord (Shared.Account.balanceAt c.accountBalances c.self) c.value
    worldMutatedSinceAdoption := true }
def baseRuntime (c : Context) (s : State) : Runtime := {state:=entryState c s,locals:=[]}
end Inv08.Release
