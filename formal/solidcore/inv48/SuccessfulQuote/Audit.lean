import Funding

open Inv48.SuccessfulQuote

#print axioms liquidationFits
#print axioms liquidation_exec
#print axioms priceGate_ok
#print axioms rounded_eq
#print axioms getter_iff
#print axioms getter_reverts
#print axioms getter_least
#print axioms getter_monotone
#print axioms ledger_conservation
#print axioms ledger_pair_fits
#print axioms created_distinct
#print axioms checkpoint_pair_fits
#print axioms transfer_effect
#print axioms transfer_exact_balances
#print axioms request_link
#print axioms request_funds

#check fun ctx => request_funds ctx .plain
#check fun ctx => request_funds ctx .operations
