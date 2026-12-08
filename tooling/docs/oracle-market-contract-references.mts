import type { ContractReference } from './contract-reference-metadata.mts'
export const oracleMarketContractReferences: ContractReference[] = [
	{
		compiledAbiFingerprint: '1216e83cf06d8a149f9916b89a1ad77310f966ab4bf97079d734109b4923b8e3',
		name: 'SharedPoolPriceFeed',
		purpose: 'Canonical REP/collateral reporting and price source for every question in one security pool and universe.',
		readAbiFingerprint: '6eea82ffcfa23e0755eeb605a3d2e796b80f9aa031650d5cd3e03c69388d2c57',
		readSurface:
			'Accepted price and freshness: `lastPrice`, `lastSettlementTimestamp`, `priceValidUntil` and `isPriceValid`. Pending reports do not extend freshness. Reports retain isolated sponsor-owned escrows. Configuration, exposure and candidate getters: `reportCandidates`, `reportOutcome`, `universeId`, `reputationToken`, `aggregateExposureAttoEth`, `validateExposure`, `conservativePrice`, `liquidationPrice`, `minimumToken1ReportAttoEth`, `minimumToken2ReportAttoRep`, `minimumToken1ReportAttoEthForPrice`, `getSettlementCallbackGasLimit`, `getRequestPriceCostAttoEth`, `reportAuthorization`, `priceValidityWindowSeconds`, `timeType`, `trackDisputes`, `OPEN_INTEREST_DIVIDER`, `REPORT_OPERATION_GAS_OVERHEAD`, `MAXIMUM_REPORT_OPERATION_DATA_BYTES`, `FEED_SETTLEMENT_GAS_OVERHEAD`, `securityPoolFactory`, `securityPool`, `openOracle`, `collateralToken`, `minimumReportCollateral`, `weth`, `initialReportPriorityFeeAttoEthPerGas`, `maximumReportPriorityFeeAttoEthPerGas`, `targetPriceErrorForDispute`, `settlementTime`, `disputeDelay`, `protocolFee`, `feePercentage`, `multiplier`, `protocolFeeRecipient`, `escalationHaltMultiplierBps`, `maxSettlementBaseFeeMultiplierBps`, `pendingReportId`, `acceptedExposureLimitAttoEth`, `acceptedRepExposureLimitAttoRep`, `acceptedEpoch`, `sponsorOperationReport`.',
		sourcePath: 'solidity/contracts/statoblast/SharedPoolPriceFeed.sol',
		securityBoundary:
			'Report liveness depends on [A16 timely inclusion](./security-model.html#assumption-a16), [A17 corrector capability](./security-model.html#assumption-a17), [A18 independent correction incentive](./security-model.html#assumption-a18), [A19 observable correctable price](./security-model.html#assumption-a19), and [A06 lifecycle executors](./security-model.html#assumption-a06).',
		readDeclarations: [
			{ name: 'reportCandidates' },
			{ name: 'reportOutcome' },
			{ name: 'universeId' },
			{ name: 'reputationToken' },
			{ name: 'aggregateExposureAttoEth' },
			{ name: 'validateExposure' },
			{ name: 'conservativePrice' },
			{ name: 'liquidationPrice' },
			{ name: 'minimumToken1ReportAttoEth' },
			{ name: 'minimumToken2ReportAttoRep' },
			{ name: 'minimumToken1ReportAttoEthForPrice' },
			{ name: 'getSettlementCallbackGasLimit' },
			{ name: 'getRequestPriceCostAttoEth' },
			{ name: 'reportAuthorization' },
			{ name: 'isPriceValid' },
			{ name: 'priceValidityWindowSeconds' },
			{ name: 'priceValidUntil' },
			{ name: 'securityPoolFactory' },
			{ name: 'securityPool' },
			{ name: 'collateralToken' },
			{ name: 'minimumReportCollateral' },
			{ name: 'initialReportPriorityFeeAttoEthPerGas' },
			{ name: 'maximumReportPriorityFeeAttoEthPerGas' },
		],
		readStorageDeclarations: [
			{ name: 'timeType' },
			{ name: 'trackDisputes' },
			{ name: 'OPEN_INTEREST_DIVIDER' },
			{ name: 'REPORT_OPERATION_GAS_OVERHEAD' },
			{ name: 'MAXIMUM_REPORT_OPERATION_DATA_BYTES' },
			{ name: 'FEED_SETTLEMENT_GAS_OVERHEAD' },
			{ name: 'openOracle' },
			{ name: 'weth' },
			{ name: 'targetPriceErrorForDispute' },
			{ name: 'settlementTime' },
			{ name: 'disputeDelay' },
			{ name: 'protocolFee' },
			{ name: 'feePercentage' },
			{ name: 'multiplier' },
			{ name: 'protocolFeeRecipient' },
			{ name: 'escalationHaltMultiplierBps' },
			{ name: 'maxSettlementBaseFeeMultiplierBps' },
			{ name: 'pendingReportId' },
			{ name: 'acceptedExposureLimitAttoEth' },
			{ name: 'acceptedRepExposureLimitAttoRep' },
			{ name: 'acceptedEpoch' },
			{ name: 'lastPrice' },
			{ name: 'lastSettlementTimestamp' },
			{ name: 'sponsorOperationReport' },
		],
		interactions: [
			{
				call: '`requestSecurityPoolPrice(proposedRepPerEthPrice, requestedInitialAttoWeth, bountyAttoEth)`',
				caller: 'Anyone',
				effect: 'Opens an independently funded report. Collateral and REP move directly from the caller to its isolated escrow; the caller receives returned funding.',
				preconditions: 'Approve this feed for exact collateral and REP; positive price; sufficient report stake; msg.value covers the committed bounty; excess ETH is refunded after candidate storage is complete; reporting window open.',
				signals: '`PriceRequested`, `ReportFundingAssigned`',
				declarations: [{ name: 'requestSecurityPoolPrice' }],
			},
			{
				call: '`requestSecurityPoolPriceWithOperations(proposedRepPerEthPrice, requestedInitialAttoWeth, bountyAttoEth, batch)`',
				caller: 'Anyone',
				effect: 'Opens a report and retains the caller as sponsor for ordered bounded capital operations after acceptance.',
				preconditions: 'Same funding checks; unexpired batch, price bounds and sufficient bounded callback gas.',
				signals: '`PriceRequested`, `ReportFundingAssigned`, `ReportOperationAttempted`',
				declarations: [{ name: 'requestSecurityPoolPriceWithOperations' }],
			},
			{
				call: '`settleReport(reportId, amount1, amount2)`',
				caller: 'The registered report escrow only',
				effect: 'Validates report economics, freshness, base-fee ceiling and exposure. An acceptance records the candidate and canonical prices before sponsor operations use the canonical price.',
				preconditions: 'Known pending candidate; authenticated escrow callback.',
				signals: '`PriceCandidateAccepted`, `PriceReported`, `PriceReportRejected`, `PriceReportDeferred`, `ReportOperationAttempted`',
				declarations: [{ name: 'settleReport' }],
			},
			{
				call: '`recoverReport(reportId)`',
				caller: 'Anyone',
				effect: 'Retries a settled candidate using stored OpenOracle amounts and timestamps. Funding withdrawal remains separate.',
				preconditions: 'Known unprocessed report with nonzero settlement timestamp. Accepting its price or attempting operations under a fresh canonical price requires base fee at or below its cap; other invalid candidates can retire above the cap.',
				signals: '`PendingReportRecovered` and report outcome events',
				declarations: [{ name: 'recoverReport' }],
			},
			{
				call: '`recoverSettledPendingReport()`',
				caller: 'Anyone',
				effect: 'Recovers the latest pending candidate through recoverReport.',
				preconditions: 'Latest candidate is settled and recoverable.',
				signals: '`PendingReportRecovered` and report outcome events',
				declarations: [{ name: 'recoverSettledPendingReport' }],
			},
		],
	},
	{
		compiledAbiFingerprint: 'a99e9e7234ebbccfd0934b5b8f9eaffd8b44f9a0bd5d2358f5307d4cfbb3bf4e',
		name: 'ShareToken',
		purpose: "Stores universe-aware ERC-1155 [outcome shares](./glossary.html#outcome-share) and materializes a holder's persistent source entitlement in selected fork branches.",
		readAbiFingerprint: 'eef3b2035fcbb74377f5d5620d4aa43038ae553409799920762cd3e5e49e217e',
		readSurface:
			'Base and relationship getters are `name`, `symbol`, `zoltar`, `securityPoolFactory`, `canonicalQuestionLedgerByUniverse`, and `recoveredCompleteSetShares`. `securityPoolFactory` is the factory that created the token, the only account that registers its question ledgers; `canonicalQuestionLedgerByUniverse(universeId)` is the only account that mints or burns that universe\u2019s shares. Standard ERC-1155 reads are `supportsInterface`, `balanceOf`, `totalSupply`, `balanceOfBatch`, and `isApprovedForAll`; protocol-specific reads are `totalSupplyForOutcome`, `maximumOutcomeSupply`, `balanceOfOutcome`, `balanceOfShares`, `getMigratedShareAmountAttoShares`, `getTokenId`, `isSourceBalanceLocked`, `isSecurityPoolRecoveryEligible`, and `balanceOfSecurityPoolRecoveryRights`. The balance getter returns unspent Invalid, Yes and No recovery rights, or all zeros when ineligible. `isSourceBalanceLocked(id, holder)` reads the actual transfer lock, including locks from migration or spending source-backed recovery rights; spending only received credits does not set it. See the [source recovery rules](./contract-inventory.html#security-pool-recovery-rights) for eligibility and complete-set recovery. Received rights are included independently of the holder\u2019s source-token balances.',
		readDeclarations: [
			{
				name: 'supportsInterface',
				sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
			},
			{
				name: 'balanceOf',
				sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
			},
			{
				name: 'totalSupply',
				sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
			},
			{
				name: 'balanceOfBatch',
				sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
			},
			{
				name: 'isApprovedForAll',
				sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
			},
			{
				name: 'totalSupplyForOutcome',
			},
			{
				name: 'maximumOutcomeSupply',
			},
			{
				name: 'balanceOfOutcome',
			},
			{
				name: 'balanceOfShares',
			},
			{
				name: 'balanceOfSecurityPoolRecoveryRights',
			},
			{
				name: 'isSecurityPoolRecoveryEligible',
			},
			{
				name: 'getMigratedShareAmountAttoShares',
			},
			{ name: 'isSourceBalanceLocked' },
			{
				name: 'getTokenId',
			},
		],
		readStorageDeclarations: [
			{
				name: 'name',
			},
			{
				name: 'symbol',
			},
			{
				name: 'zoltar',
			},
			{
				name: 'securityPoolFactory',
			},
			{
				name: 'canonicalQuestionLedgerByUniverse',
			},
			{
				name: 'recoveredCompleteSetShares',
			},
		],
		sourcePath: 'solidity/contracts/statoblast/tokens/ShareToken.sol',
		interactions: [
			{
				call: '`setApprovalForAll(operator, approved)`',
				caller: 'Any token account setting its own operator approval',
				effect: "Sets or clears the operator's authority over all of the caller's outcome-token balances.",
				declarations: [
					{
						name: 'setApprovalForAll',
						sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
					},
				],
				preconditions: 'The operator differs from the caller and from the token itself, which `isApprovedForAll` always reports as an operator.',
				signals: '`ApprovalForAll`',
			},
			{
				call: '`safeTransferFrom(from, to, id, value)` and `safeTransferFrom(from, to, id, value, data)`',
				caller: 'Share holder or approved ERC-1155 operator',
				effect: 'Transfers one outcome-token balance without changing supply.',
				declarations: [
					{
						name: 'safeTransferFrom',
						sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
					},
				],
				preconditions:
					'Caller holds the source balance or has operator approval; the source account has neither materialized that token into a child branch nor spent source-backed recovery rights by transferring or consuming them; destination is nonzero; the source balance is sufficient; under [A22 asset-recipient compatibility](./security-model.html#assumption-a22), a contract recipient accepts the ERC-1155 callback.',
				signals: '`TransferSingle`',
			},
			{
				call: '`safeBatchTransferFrom(from, to, ids, values)` and `safeBatchTransferFrom(from, to, ids, values, data)`',
				caller: 'Source account or approved ERC-1155 operator',
				effect: 'Transfers each listed outcome-token balance without changing supply. Empty batches change no balances.',
				declarations: [
					{
						name: 'safeBatchTransferFrom',
						sourcePath: 'solidity/contracts/statoblast/tokens/ERC1155.sol',
					},
				],
				preconditions:
					'ID and value array lengths match; caller is the source account or has operator approval; destination is nonzero; no listed source token is locked by child materialization or spending source-backed recovery rights; source balances are sufficient. Under [A22 asset-recipient compatibility](./security-model.html#assumption-a22), a contract recipient must accept the ERC-1155 callback, including for an empty batch.',
				signals: '`TransferBatch`, including empty batches',
			},
			{
				call: '`transferSecurityPoolRecoveryRights(sourceUniverse, recipient, amountsAttoShares)`',
				caller: 'Recovery-right holder transferring only their own rights; ERC-1155 operator approval does not authorize this call',
				effect:
					'Transfers the specified Invalid, Yes and No recovery rights independently. Source and child token balances and every branch migration entitlement remain intact. Received credits are spent first; spending source-backed rights locks that source token against transfer. No token-receiver callback is invoked.',
				declarations: [
					{
						name: 'transferSecurityPoolRecoveryRights',
					},
				],
				preconditions:
					'Canonical source is a security pool question in a forked universe with `isSecurityPoolRecoveryEligible(sourceUniverse) == true` (`No live source recovery right`); recipient is a different nonzero account; at least one amount is positive; every amount fits its corresponding unspent recovery-right balance.',
				signals: '`SecurityPoolRecoveryRightsTransferred`',
			},
			{
				call: '`consumeSecurityPoolRecoveryCompleteSets(sourceUniverse, holder, amountAttoShares)`',
				caller: 'The configured fork coordinator of the canonical source question ledger\u2019s security pool (`Only security pool recovery authority`)',
				effect:
					'Consumes equal amounts of Invalid, Yes and No recovery rights, using independently received credits before source-backed rights. Spending a source-backed right locks that source token against transfer; spending received credits alone does not. Source balances and every branch\u2019s migration rights remain intact. Returns cumulative consumed shares.',
				declarations: [
					{
						name: 'consumeSecurityPoolRecoveryCompleteSets',
					},
				],
				preconditions:
					'Canonical source is a security pool question in a forked universe with `isSecurityPoolRecoveryEligible(sourceUniverse) == true` (`No live source recovery right`); positive amount no greater than any of the holder\u2019s three unspent recovery-right balances. The coordinator authenticates the holder and calculates the corresponding cash payout.',
				signals: '`SecurityPoolRecoveryRightsConsumed`',
			},
			{
				call: '`migrate(fromId, targetOutcomeIndexes)`',
				caller: 'Holder of the source token ID',
				effect:
					"If needed, first puts the source question ledger into fork mode and records its fork snapshot; this applies to an operational source and to a ledger that was prepared in its universe but never activated before that universe forked. A single-target call may lazily materialize that child's question ledger once the security pool's fork branch into that universe is active; it never prepares, starts, or activates the branch itself, so the call stays within the transaction gas limit. It keeps and locks the holder's source entitlement, then mints each selected child-universe token ID up to the current source balance. Later source additions materialize only the unminted delta. A contract holder receives the ERC-1155 single-receiver callback for each mint; rejection rolls back the mint and preceding fork or child setup.",
				declarations: [
					{
						name: 'migrate',
					},
				],
				preconditions:
					'Source universe forked; for a security pool question, `isSecurityPoolRecoveryEligible(sourceUniverse)` is true (`ShareToken question finalized before fork`): shares of a question whose claims were final before the fork redeem in the source universe; a canonical source question ledger that is not yet `PoolForked` has no final outcome, because `QuestionForker.initiateQuestionLedgerFork` rejects one (`Question finalized before fork`); an inherited fixed outcome is final from its branch activation, so its shares redeem in that universe and cannot migrate; positive source balance; nonempty, strictly increasing, well-formed outcomes; every target in a multi-target call already has a canonical child question ledger; a single target without one requires the security pool\u2019s fork branch into that universe to be active (`Fork branch not active: run prepareBranch, startBranch and finalizeBranch first`); each target is an immediate native child, including when its bound question contract skips intermediate reporter ancestors; at least one selected child has an unmaterialized balance; under [A22 asset-recipient compatibility](./security-model.html#assumption-a22), a contract holder accepts `onERC1155Received` for every target mint.',
				signals: 'Canonical child preparation may emit `DeployQuestionLedger`. Successful materialization emits ERC-1155 `TransferSingle` and `Migrate` for each target.',
			},
			{
				call: '`registerQuestionLedger(universeId, questionLedger)`',
				caller: '`securityPoolFactory` only (`ShareToken caller is not its security pool factory`)',
				effect: 'Makes `questionLedger` the universe\u2019s `canonicalQuestionLedgerByUniverse`, the only account that mints or burns its shares. The factory calls this in the call that deploys and registers the ledger, for an origin ledger and for each fork child the `QuestionForker` has it deploy.',
				declarations: [
					{
						name: 'registerQuestionLedger',
					},
				],
				preconditions: 'The universe has no canonical question ledger yet (`ShareToken universe already has a canonical pool`).',
				signals: 'None; the factory emits `DeployQuestionLedger`.',
			},
			{
				call: '`mintCompleteSets(universeId, account, amountAttoShares)`',
				caller: 'The universe\u2019s canonical `QuestionLedger`',
				effect: "Mints `amountAttoShares` each of Invalid, Yes, and No to `account`, then invokes its ERC-1155 batch-receiver callback when it is a contract. Rejection rolls back the mint and the question ledger's surrounding transaction.",
				declarations: [
					{
						name: 'mintCompleteSets',
					},
				],
				preconditions:
					'Caller is the universe\u2019s canonical question ledger (`ShareToken caller is not authorized to mint complete sets`); `account` is nonzero; `amountAttoShares` is positive; under [A22 asset-recipient compatibility](./security-model.html#assumption-a22), a contract account accepts `onERC1155BatchReceived`.',
				signals: '`TransferBatch` on a successful callback',
			},
			{
				call: '`burnCompleteSets(universeId, owner, amountAttoShares)`',
				caller: 'The universe\u2019s canonical `QuestionLedger`',
				effect: 'Burns `amountAttoShares` each of Invalid, Yes, and No from `owner`; global outcome supplies may differ.',
				declarations: [
					{
						name: 'burnCompleteSets',
					},
				],
				preconditions: 'Caller is the universe\u2019s canonical question ledger (`ShareToken caller is not authorized to burn complete sets`); `owner` is nonzero and has at least `amountAttoShares` of every outcome. Each remaining source balance must still cover its already-separated recovery rights.',
				signals: '`TransferBatch`',
			},
			{
				call: '`burnTokenId(tokenId, owner)`',
				caller: 'The universe\u2019s canonical `QuestionLedger`',
				effect: "Burns `owner`'s full balance of `tokenId` and returns the burned amount.",
				declarations: [
					{
						name: 'burnTokenId',
					},
				],
				preconditions: '`owner` is nonzero; caller is the canonical question ledger of the token\u2019s universe (`ShareToken caller is not authorized to burn this token id`); no source-backed recovery rights have already been separated for this token.',
				signals: '`TransferSingle`, including when the burned balance is zero',
			},
		],
	},
]
