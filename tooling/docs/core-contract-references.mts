import type { ContractReference } from './contract-reference-metadata.mts'
export const coreContractReferences: ContractReference[] = [
	{
		compiledAbiFingerprint: 'fb65e8a3f4c5f13c8996e95081f58b6c5d865d7a90d97c67fcc59db43ef7fddd',
		name: 'ZoltarQuestionData',
		purpose: 'Creates immutable, content-addressed scalar or categorical questions and exposes their display metadata.',
		readAbiFingerprint: '016fcfe414b70b5b5cd21d12287325b4e75ccd861e003316a8c6a26a6dab666e',
		readSurface:
			'Use `getQuestionId` before submission; `questionCreatedTimestamp` and `questions` for direct lookup; `getQuestionCount` and `getQuestions` for indexed or paged discovery; and `getQuestionEndDate`, `getOutcomeLabels`, `isMalformedAnswerOption`, and `getAnswerOptionName` when validating or displaying answers. In the `QuestionData` tuple, `startTime` and `endTime` are `uint48`, while `numTicks` is `uint120`; clients must use these exact widths because they determine the `getQuestionId` and `createQuestion` selectors. An unregistered question has no valid scalar answer: both answer getters treat everything except canonical Invalid as malformed. When a scalar range spans fewer 18-decimal units than it has ticks, a tick whose value is rounded down is named with its index, for example `0 (tick 1 of 2)`, so distinct answers never share a name.',
		readDeclarations: [
			{
				name: 'getQuestionId',
			},
			{
				name: 'getQuestionCount',
			},
			{
				name: 'getQuestions',
			},
			{
				name: 'getQuestionEndDate',
			},
			{
				name: 'getOutcomeLabels',
			},
			{
				name: 'isMalformedAnswerOption',
			},
			{
				name: 'getAnswerOptionName',
			},
		],
		readStorageDeclarations: [
			{
				name: 'questionCreatedTimestamp',
			},
			{
				name: 'questions',
			},
		],
		sourcePath: 'solidity/contracts/ZoltarQuestionData.sol',
		interactions: [
			{
				call: '`createQuestion(questionData, outcomeOptions)`',
				caller: 'Anyone',
				effect: 'Stores the question at its deterministic content hash, records the creation timestamp, appends it to discovery order, and stores categorical labels when supplied.',
				declarations: [
					{
						name: 'createQuestion',
					},
				],
				preconditions:
					'Question ID not already created; end time is on or after start time. Scalar questions use no labels, require display maximum greater than minimum, and positive ticks. Categorical labels use 1–64 printable ASCII characters with single interior spaces, must be unique ignoring ASCII case, and cannot use the reserved protocol names Invalid or Malformed (`Reserved protocol outcome label`). Their `keccak256(abi.encode(label))` values are strictly descending.',
				signals: '`QuestionCreated`',
			},
		],
	},
	{
		compiledAbiFingerprint: 'b5f0ea6cb3858a6d8262ad46a6d300ce21393a16f32229c283141bfe30771b68',
		name: 'Zoltar',
		purpose: 'Registers universe forks, charges the [fork haircut](./glossary.html#fork-haircut), and mints branch-specific [child REP](./glossary.html#child-rep).',
		readAbiFingerprint: '4d2bd40cc0b1cab13197c148121e27bd42d58c2df0afd49e0b083c8c6b9b63eb',
		readSurface:
			'Use `universes`, `forkThresholdDivisor`, `forkBurnDivisor`, `zoltarQuestionData`, `genesisReputationToken`, `childReputationTokenCount`, `getForkTime`, `getRepToken`, `getForkThresholdAttoRep`, `getUniverseTheoreticalSupplyAttoRep`, `getChildUniverseId`, `getDeployedChildUniverses`, `getMigrationRepBalanceAttoRep`, and `getChildMigrationRepAmountsAttoRep` to reconstruct universe and migration state. A universe’s `forkQuestionId` is the question it forked on and stays zero until it forks; the question that created a child universe is its parent’s `forkQuestionId`. Zoltar has no fork cooldown: a child universe can fork as soon as it exists, and `forkUniverse` reverts with `Unknown universe` for an ID with no REP token. Statoblast owner-choice and recapitalization deadlines are not Zoltar state. The child migration getter accepts an array of child universe IDs and returns cumulative amounts in the same order, with zero for unused IDs. Before the first genesis fork, theoretical supply follows the external REP token minus Zoltar burns. The external token’s gross theoretical supply must remain at least the cumulative Zoltar genesis burns and at most 11,000,000 REP (18 decimals). Outside that range, the supply getter and dependent genesis fork and burn calls revert, even if the net supply would fit. At the first genesis fork the net value is frozen; that fork freezes the child admission caps. Later external supply changes do not enlarge them. The fork threshold is the live universe theoretical supply divided by `forkThresholdDivisor`, rounded up, so every nonzero-supply universe has a positive fork cost. `UniverseInitialized` contains the genesis supply snapshot. Read the current supply from `getUniverseTheoreticalSupplyAttoRep` and discover children and their REP tokens through `DeployChild`. The [constructor](solidity/contracts/Zoltar.sol) enforces the genesis REP supply and divisor bounds. Genesis REP uses ordinary ERC-20 approvals because the configured mainnet genesis tokens, Augur V2’s REP Yes and REP No fork child tokens, do not implement ERC-2612 or ERC-3009. [Mainnet genesis tokens](../explanation/zoltar.html#mainnet-genesis-tokens) explains their supply growth and the low REP No fork threshold.',
		securityBoundary: 'These calls depend on [A15 intended question selection](./security-model.html#assumption-a15) and [A25 safe immutable parameters](./security-model.html#assumption-a25).',
		readDeclarations: [
			{
				name: 'getForkTime',
			},
			{
				name: 'getRepToken',
			},
			{
				name: 'getForkThresholdAttoRep',
			},
			{
				name: 'getUniverseTheoreticalSupplyAttoRep',
			},
			{
				name: 'getChildUniverseId',
			},
			{
				name: 'getDeployedChildUniverses',
			},
			{
				name: 'getMigrationRepBalanceAttoRep',
			},
			{
				name: 'getChildMigrationRepAmountsAttoRep',
			},
		],
		readStorageDeclarations: [
			{
				name: 'universes',
			},
			{
				name: 'forkThresholdDivisor',
			},
			{
				name: 'forkBurnDivisor',
			},
			{
				name: 'zoltarQuestionData',
			},
			{
				name: 'genesisReputationToken',
			},
			{
				name: 'childReputationTokenCount',
			},
		],
		sourcePath: 'solidity/contracts/Zoltar.sol',
		interactions: [
			{
				call: '`forkUniverse(universeId, questionId, maximumThresholdAttoRep)`',
				caller: 'Any address able to fund the current fork threshold',
				effect: 'Records the fork, removes threshold REP from the parent universe, and credits the caller with the threshold minus the uncredited fork haircut.',
				declarations: [
					{
						name: 'forkUniverse',
					},
				],
				preconditions: 'Initialized and unforked universe; existing ended question; sufficient caller REP; the live fork threshold must not exceed the caller’s maximum. Genesis REP requires allowance; child REP is burned directly without allowance.',
				signals: 'The REP burn events (genesis REP `Transfer` to the burn address, or child REP `Transfer` and `Burn`), then `UniverseForked`',
			},
			{
				call: '`burnRep(universeId, amountAttoRep)`',
				caller: 'Any REP holder; the caller can burn only its own balance',
				effect: 'Permanently removes REP without creating migration credit; escalation settlement uses this to burn the [escalation haircut](./glossary.html#escalation-haircut) when its own fork has not already paid it.',
				declarations: [
					{
						name: 'burnRep',
					},
				],
				preconditions: 'Initialized universe; positive amount; sufficient caller REP and theoretical supply. Genesis REP requires allowance.',
				signals: 'The REP burn events (genesis REP `Transfer` to the burn address, or child REP `Transfer` and `Burn`), then `RepBurned`',
			},
			{
				call: '`ensureChild(universeId, outcomeIndex)`',
				caller: 'Anyone',
				effect: 'Returns the child universe ID, first deploying the deterministic child REP token and initializing the child universe if the child does not exist yet. An existing child is returned unchanged.',
				declarations: [
					{
						name: 'ensureChild',
					},
				],
				preconditions: 'For a missing child: parent forked and outcome well formed.',
				signals: '`ReputationTokenInitialized` and `DeployChild` only when the child is deployed',
			},
			{
				call: '`addRepToMigrationBalance(universeId, amountAttoRep)`',
				caller: 'Parent REP holder',
				effect: "Burns or sinks additional parent REP and increases the caller's reusable migration balance.",
				declarations: [
					{
						name: 'addRepToMigrationBalance',
					},
				],
				preconditions: 'Universe forked; sufficient caller REP. Genesis REP requires allowance; child REP is burned directly without allowance.',
				signals: 'The REP burn events (genesis REP `Transfer` to the burn address, or child REP `Transfer` and `Burn`), then `MigrationRepAdded`',
			},
			{
				call: '`splitMigrationRep(universeId, amountAttoRep, outcomeIndexes, preparationAttoRep)`',
				caller: 'Migration-balance or parent REP holder',
				effect:
					'When `preparationAttoRep` is positive, first adds it to migration credit as `addRepToMigrationBalance` does; then mints `amountAttoRep` of child REP into every selected branch, deploying missing children lazily. Both steps revert together on failure. Callers compute any preparation shortfall from cumulative child migration amounts, rather than current child token holdings.',
				declarations: [
					{
						name: 'splitMigrationRep',
					},
				],
				preconditions: "Universe forked; positive split amount; nonempty list of well-formed outcomes in any order; sufficient parent REP for the exact `preparationAttoRep` supplied (genesis REP requires allowance; child REP needs none); the cumulative amount per child must not exceed the caller's migration balance.",
				signals: 'The `addRepToMigrationBalance` signals when `preparationAttoRep` is positive; `ReputationTokenInitialized` and `DeployChild` when children are deployed; child REP `Transfer`, then `MigrationRepSplit`, per selected branch',
			},
		],
	},
	{
		compiledAbiFingerprint: '8760cd87bfea4683e3a9c720e71de5fb33bb14e1f4ae5cf56b5b4f8b94478406',
		name: 'ReputationToken',
		purpose: 'Implements universe-specific ERC-20 REP, ERC-2612 permits, and ERC-3009 transfers while enforcing the supply ceiling maintained by Zoltar.',
		readAbiFingerprint: '1cedbd5efbd60e56cb8f88586096eba913a58cbf7fc5d9908649ea4cc8a0658b',
		readSurface:
			'Use `getTotalTheoreticalSupply`, `zoltar`, `universeId`, and `repNumber` to identify the token and its supply ceiling; the standard ERC-20 reads `name`, `symbol`, `decimals`, `totalSupply`, `balanceOf`, and `allowance` for balances; and `nonces`, `DOMAIN_SEPARATOR`, and `authorizationState` to build and check ERC-2612 and ERC-3009 signatures.',
		readDeclarations: [
			{
				name: 'getTotalTheoreticalSupply',
			},
			{
				name: 'name',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'symbol',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'decimals',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'totalSupply',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'balanceOf',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'allowance',
				sourcePath: 'solidity/contracts/ERC20.sol',
			},
			{
				name: 'nonces',
				sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
			},
			{
				name: 'DOMAIN_SEPARATOR',
				sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
			},
			{
				name: 'authorizationState',
				sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
			},
		],
		readStorageDeclarations: [
			{
				name: 'zoltar',
			},
			{
				name: 'universeId',
			},
			{
				name: 'repNumber',
			},
		],
		sourcePath: 'solidity/contracts/ReputationToken.sol',
		interactions: [
			{
				call: '`initialize(universeId, totalTheoreticalSupplyAttoRep, repNumber)`',
				caller: '`Zoltar` only',
				effect: 'Atomically assigns the child universe, global display sequence, name, symbol, and theoretical-supply ceiling used to bound migration mints.',
				declarations: [
					{
						name: 'initialize',
					},
				],
				preconditions: 'Called once by Zoltar as part of child-universe creation, with a nonzero universe. Zoltar always supplies a nonzero REP number and a nonzero theoretical supply of at most 11 million REP.',
				signals: '`ReputationTokenInitialized`',
			},
			{
				call: '`mint(account, valueAttoRep)`',
				caller: '`Zoltar` only',
				effect: 'Mints branch REP to an account.',
				declarations: [
					{
						name: 'mint',
					},
				],
				preconditions: '`account` is nonzero; resulting ERC-20 supply does not exceed theoretical supply.',
				signals: 'ERC-20 `Transfer` from the zero address',
			},
			{
				call: '`burn(account, valueAttoRep)`',
				caller: '`Zoltar` only',
				effect: 'Burns account REP and reduces both actual and theoretical supply by the same amount.',
				declarations: [
					{
						name: 'burn',
					},
				],
				preconditions: '`account` is nonzero and has sufficient REP; theoretical supply covers the burn.',
				signals: '`Burn` and ERC-20 `Transfer`',
			},
			{
				call: '`transfer(to, value)`',
				caller: 'REP holder',
				effect: 'Moves REP from the caller without changing actual or theoretical supply.',
				declarations: [
					{
						name: 'transfer',
						sourcePath: 'solidity/contracts/ERC20.sol',
					},
				],
				preconditions: 'Destination is nonzero; caller has sufficient balance.',
				signals: '`Transfer`',
			},
			{
				call: '`approve(spender, value)`',
				caller: 'Any REP account setting its own allowance',
				effect: 'Replaces the named spender allowance without moving REP.',
				declarations: [
					{
						name: 'approve',
						sourcePath: 'solidity/contracts/ERC20.sol',
					},
				],
				preconditions: 'Spender is nonzero.',
				signals: '`Approval`',
			},
			{
				call: '`transferFrom(from, to, value)`',
				caller: 'A spender with sufficient allowance from `from`',
				effect: 'Moves REP from `from`; a finite allowance decreases by `value`, while an infinite allowance remains unchanged. Neither allowance path emits `Approval`.',
				declarations: [
					{
						name: 'transferFrom',
						sourcePath: 'solidity/contracts/ERC20.sol',
					},
				],
				preconditions: 'Source and destination are nonzero; source has sufficient balance; caller has sufficient allowance, including when caller equals source.',
				signals: '`Transfer` only',
			},
			{
				call: '`permit(owner, spender, value, deadline, v, r, s)`',
				caller: "Anyone presenting the owner's valid ERC-2612 signature",
				effect: "Sets the signed allowance and advances the owner's permit nonce.",
				declarations: [
					{
						name: 'permit',
						sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
					},
				],
				preconditions: 'Deadline has not passed; signature matches the current chain, token domain, owner, spender, value, and nonce.',
				signals: '`Approval`',
			},
			{
				call: '`transferWithAuthorization(from, to, value, validAfter, validBefore, nonce, v, r, s)`',
				caller: "Anyone presenting the source's valid ERC-3009 signature",
				effect: 'Consumes the authorization nonce and transfers the exact signed amount to the signed recipient.',
				declarations: [
					{
						name: 'transferWithAuthorization',
						sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
					},
				],
				preconditions: 'The strict validity window is open; the nonce is unused; signature fields and source balance are valid.',
				signals: '`AuthorizationUsed` and `Transfer`',
			},
			{
				call: '`receiveWithAuthorization(from, to, value, validAfter, validBefore, nonce, v, r, s)`',
				caller: "The signed recipient presenting the source's valid ERC-3009 signature",
				effect: 'Consumes the authorization nonce and transfers the exact signed amount to the caller-bound recipient.',
				declarations: [
					{
						name: 'receiveWithAuthorization',
						sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
					},
				],
				preconditions: 'Caller equals the signed recipient; the strict validity window is open; the nonce is unused; signature fields and source balance are valid.',
				signals: '`AuthorizationUsed` and `Transfer`',
			},
			{
				call: '`cancelAuthorization(authorizer, nonce, v, r, s)`',
				caller: "Anyone presenting the authorizer's valid ERC-3009 cancellation signature",
				effect: 'Marks the authorization nonce as consumed without transferring tokens.',
				declarations: [
					{
						name: 'cancelAuthorization',
						sourcePath: 'solidity/contracts/vendor/authorization/ERC20Authorization.sol',
					},
				],
				preconditions: 'The nonce is unused and the cancellation signature matches the authorizer.',
				signals: '`AuthorizationCanceled`',
			},
		],
	},
	{
		compiledAbiFingerprint: '9c503157f299d12998077453e961052066f78961132b3297b8a80c6ba537921c',
		name: 'SecurityPoolFactory',
		purpose: 'Deploys every security pool from pinned creation code and shared module implementations, and deploys and registers their question ledgers and shared price feeds. No standalone deployment entry point exists.',
		readAbiFingerprint: '07d5068f563c40e7c3175a508e7596554f4618540c3962cbcf8212a28829a574',
		readSurface:
			'Each question derives its start bond as max(1 REP, universe theoretical REP supply / 10,000,000). `questionLedgerDeploymentCount` and strict `questionLedgerDeploymentsRange` enumerate canonical question ledgers. `isSecurityPool` is true only for a security pool this factory deployed, and `securityPoolCreationCodeHash` is the hash of the only creation code it deploys. `securityPoolCount` and strict `securityPoolsRange` enumerate, in registration order, the factory-deployed security pools that have configured their namespace; a security pool is listed in the transaction that deploys it, when its `initialize` calls `initializeSecurityPoolPriceFeed`. The factory holds the only registry of question ledgers: `getQuestionLedger(securityPool, questionId, universeId)` returns a security pool\u2019s canonical ledger of a question in a universe, or zero, and `securityPoolOf` returns the security pool of a canonical ledger and zero for any other address. `sharedPriceFeeds` is indexed by security pool and universe; each feed is a clone of `sharedPriceFeedImplementation`. Every question ledger is a CREATE2 clone of `questionLedgerImplementation`, which this factory\u2019s constructor deploys, salted with `keccak256(abi.encode(securityPool, questionId, universeId))`; a question\u2019s share token is salted with `keccak256(abi.encode(securityPool, questionId))`. `maximumReportCollateral` exposes the largest collateral report floor whose escalation halt fits the oracle amount domain. `maximumReportPriorityFeeAttoEthPerGas` returns the shared price feed implementation\u2019s `maximumReportPriorityFeeAttoEthPerGas`, the ceiling a security pool\u2019s constructor uses to reject an over-cap priority fee before setup. `zoltar` identifies the protocol root.',
		readDeclarations: [
			{ name: 'maximumReportCollateral' },
			{ name: 'maximumReportPriorityFeeAttoEthPerGas' },
			{
				name: 'questionLedgerDeploymentCount',
			},
			{
				name: 'questionLedgerDeploymentsRange',
			},
			{
				name: 'securityPoolCount',
			},
			{
				name: 'securityPoolsRange',
			},
			{
				name: 'getQuestionLedger',
			},
		],
		readStorageDeclarations: [
			{
				name: 'securityPoolOf',
			},
			{
				name: 'isSecurityPool',
			},
			{
				name: 'securityPoolCreationCodeHash',
			},
			{
				name: 'sharedPriceFeeds',
			},
			{
				name: 'sharedPriceFeedImplementation',
			},
			{
				name: 'questionLedgerImplementation',
			},
			{
				name: 'zoltar',
			},
		],
		sourcePath: 'solidity/contracts/statoblast/factories/SecurityPoolFactory.sol',
		interactions: [
			{
				call: '`deploySecurityPool(creationCode, configuration)`',
				caller: 'Anyone',
				effect:
					'Deploys a `SecurityPool` whose leading constructor arguments are this factory and its eleven pinned module implementations, records it in `isSecurityPool`, calls the security pool\u2019s `initialize`, and returns its address. The security pool constructor creates its modules as EIP-1167 clones of those implementations, so the pool is fully set up when this call returns. The deployment uses CREATE2 with a salt derived from the caller and the number of security pools that caller has deployed, so the address depends on its creator and no other deployment can occupy it. `configuration` is the ABI encoding of the origin configuration, question horizon, admission policy and economics, in that order: the only values the creator chooses.',
				declarations: [
					{
						name: 'deploySecurityPool',
					},
				],
				preconditions:
					'`keccak256(creationCode)` equals `securityPoolCreationCodeHash` (`Security pool creation code is not canonical`); `configuration` is exactly 13 words (`Security pool configuration length invalid`). The security pool constructor\u2019s and `initialize`\u2019s own checks apply and revert the deployment.',
				signals: '`SecurityPoolDeployed` with the security pool and the caller, followed in the same transaction by `SecurityPoolRegistered` and `SharedPriceFeedRegistered` for the origin universe.',
			},
			{
				call: '`initializeSecurityPoolPriceFeed(universeId, priorityFee)`',
				caller: 'A security pool this factory deployed, within its own caller-address namespace',
				effect: 'Creates the caller namespace\u2019s oracle configuration from the priority fee, appends the caller to the security pool registry, and deploys the namespace\u2019s feed for that universe. A security pool\u2019s `initialize` calls this once, in the transaction that deploys the pool.',
				declarations: [
					{
						name: 'initializeSecurityPoolPriceFeed',
					},
				],
				preconditions:
					'The caller has not configured its namespace before (`Security pool already configured`). The security pool’s constructor already required the universe to have a REP token and a nonzero priority fee at most the shared price feed implementation’s `maximumReportPriorityFeeAttoEthPerGas`, and required the universe to be unforked. The feed starts without an accepted price. The caller satisfies `isSecurityPool` (`Security pool is not canonical`), so no other contract can open a namespace. This call neither registers a question nor allocates REP.',
				signals: 'Returns the new feed address and emits `SecurityPoolRegistered` and `SharedPriceFeedRegistered` with the security pool, universe and feed address.',
			},
			{
				call: '`initializeSecurityPoolPriceFeedForUniverse(universeId)`',
				caller: 'A security pool, within its own caller-address namespace',
				effect: 'Creates or retrieves the caller namespace\u2019s feed for an already registered child universe, using the oracle configuration from the namespace\u2019s `initializeSecurityPoolPriceFeed` call. No question needs to be deployed first.',
				declarations: [
					{
						name: 'initializeSecurityPoolPriceFeedForUniverse',
					},
				],
				preconditions: 'The caller has configured its namespace (`Security pool configuration missing`). The factory does not check the target universe: a canonical security pool calls this only to activate a fork child it has already prepared, so the child has a security pool clock and a REP token.',
				signals: 'Returns the canonical feed address. A newly deployed feed emits `SharedPriceFeedRegistered`.',
			},
			{
				call: '`prepareSecurityPoolPriceFeed(source, universeId)`',
				caller: 'Anyone',
				effect: 'Creates or retrieves a target universe feed in the canonical source question ledger\u2019s security pool namespace without moving provider capital.',
				declarations: [
					{
						name: 'prepareSecurityPoolPriceFeed',
					},
				],
				preconditions: 'Canonical source question ledger registered to a security pool; the security pool clock recognizes the target; the target REP token exists.',
				signals: 'Returns the canonical feed address. A newly deployed feed emits `SharedPriceFeedRegistered`.',
			},
			{
				call: '`deploySecurityPoolQuestionLedger(universeId, questionId, statoblastSecurityMultiplierBps, initialReportPriorityFeeAttoEthPerGas)`',
				caller: 'A security pool with a configured namespace, within its own caller-address namespace',
				effect:
					'Creates a separate origin ledger clone and share token in the caller namespace, referencing the canonical namespace/universe shared REP/collateral feed, initializes the ledger, records it in the registry and `securityPoolOf`, and makes it the share token\u2019s canonical ledger for the universe, all in the same call. Security pool admission calls this from the security pool contract, after its immutable admission policy allows the question; it then enforces the question horizon, with failure reverting deployment.',
				declarations: [
					{
						name: 'deploySecurityPoolQuestionLedger',
					},
				],
				preconditions:
					'The caller has configured its namespace (`Security pool configuration missing`), which only a factory-deployed security pool can do. The question exists (`Question does not exist`), has not ended, has exactly the outcomes `Yes` and `No`, and the universe escalation threshold exceeds the initial escalation deposit; the caller has no ledger of this question in the universe yet (`Question ledger already deployed`). The calling canonical security pool guarantees its validated multiplier, its stored priority fee, an unforked origin universe and that universe\u2019s REP token, so the factory does not recheck them. The namespace is derived from msg.sender and cannot be supplied on behalf of another security pool.',
				signals: '`DeployQuestionLedger`',
			},
			{
				call: '`prepareSecurityPoolChildPriceFeed(parent, outcomeIndex)`',
				caller: 'Anyone',
				effect: 'Prepares the child universe\u2019s REP token and shared feed in a separate transaction before creating a child question ledger. Repeated preparation returns the same feed without moving capital or selecting any owner\u2019s migration.',
				declarations: [
					{
						name: 'prepareSecurityPoolChildPriceFeed',
					},
				],
				preconditions: 'The parent is a canonical question ledger in PoolForked state. Its namespace and oracle configuration determine the feed; Zoltar determines the selected child universe and its REP token.',
				signals: 'Returns the canonical child feed address. A newly deployed feed emits `SharedPriceFeedRegistered`. Child REP deployment may emit Zoltar events.',
			},
			{
				call: '`deployChildQuestionLedger(parent, universeId)`',
				caller: '`QuestionForker` only (`Only question forker`)',
				effect:
					'Creates and initializes a canonical child question ledger clone with the parent\u2019s security pool, question, share token and security multiplier and its security pool\u2019s branch feed, records it in the registry and `securityPoolOf`, and makes it the share token\u2019s canonical ledger for the universe.',
				declarations: [
					{
						name: 'deployChildQuestionLedger',
					},
				],
				preconditions:
					'Parent is a canonical question ledger (`Parent pool is not canonical`); a security pool child feed has already been prepared (`Prepare shared child price feed`); the security pool has no ledger of the question in the target universe yet (`Question ledger already deployed`); the ledger initialization succeeds.',
				signals: '`DeployQuestionLedger`',
			},
		],
	},
]
