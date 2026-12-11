import { encodeAbiParameters, getCreate2Address, getCreateAddress, keccak256, toHex, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'

type QuestionLedgerCoreAddresses = {
	escalationGameFactory: Address
	securityPoolFactory: Address
	shareTokenFactory: Address
	zoltar: Address
}

type QuestionLedgerAddressConfig = {
	getEscalationGameInitCode: (questionLedger: Address, repToken: Address) => Hex
	getInfraContracts: () => QuestionLedgerCoreAddresses
	getPriceFeedAddress: (securityPool: Address, universeId: bigint) => Address
	getRepTokenAddress: (universeId: bigint) => Address
	/** Init code of a bound clone of `implementation`, as `SecurityPoolBoundClones.initCode` builds it. */
	getBoundCloneInitCode: (implementation: Address, bindings: Hex) => Hex
	getShareTokenInitCode: (securityPoolFactory: Address, zoltarAddress: Address, questionId: bigint) => Hex
}

/** The factory constructor creates only the question ledger implementation, at its first nonce. */
export function getQuestionLedgerImplementationAddress(securityPoolFactory: Address) {
	return getCreateAddress({ from: securityPoolFactory, nonce: 1n })
}

/** Bindings of a question ledger clone, in `QuestionLedger`'s order, as the security pool factory appends them. */
export function questionLedgerCloneBindings(ledger: { securityPool: Address; parent: Address; shareToken: Address; priceFeed: Address; repToken: Address; universeId: bigint; questionId: bigint; statoblastSecurityMultiplierBps: bigint }): Hex {
	return encodeAbiParameters(
		[
			{
				type: 'tuple',
				components: [
					{ name: 'securityPool', type: 'address' },
					{ name: 'parent', type: 'address' },
					{ name: 'shareToken', type: 'address' },
					{ name: 'priceFeed', type: 'address' },
					{ name: 'repToken', type: 'address' },
					{ name: 'universeId', type: 'uint248' },
					{ name: 'questionId', type: 'uint256' },
					{ name: 'statoblastSecurityMultiplierBps', type: 'uint256' },
				],
			},
		],
		[ledger],
	)
}

export function createQuestionLedgerAddressHelper(config: QuestionLedgerAddressConfig) {
	/** Addresses the security pool factory derives for `securityPool`'s question ledger of `questionId` in `universeId`. */
	const getQuestionLedgerAddresses = (parent: Address, universeId: bigint, questionId: bigint, statoblastSecurityMultiplierBps: bigint, securityPool: Address) => {
		const infraContracts = config.getInfraContracts()
		const repToken = config.getRepTokenAddress(universeId)
		const priceFeed = config.getPriceFeedAddress(securityPool, universeId)
		const shareToken = getCreate2Address({
			bytecode: config.getShareTokenInitCode(infraContracts.securityPoolFactory, infraContracts.zoltar, questionId),
			from: infraContracts.shareTokenFactory,
			// One share token per security pool question, shared by every universe.
			salt: keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }], [securityPool, questionId])),
		})
		const questionLedger = getCreate2Address({
			bytecode: config.getBoundCloneInitCode(getQuestionLedgerImplementationAddress(infraContracts.securityPoolFactory), questionLedgerCloneBindings({ securityPool, parent, shareToken, priceFeed, repToken, universeId, questionId, statoblastSecurityMultiplierBps })),
			from: infraContracts.securityPoolFactory,
			salt: keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }, { type: 'uint248' }], [securityPool, questionId, universeId])),
		})
		const escalationGame = getCreate2Address({
			bytecode: config.getEscalationGameInitCode(questionLedger, repToken),
			from: infraContracts.escalationGameFactory,
			salt: toHex(0, { size: 32 }),
		})

		return {
			escalationGame,
			priceFeed,
			questionLedger,
			shareToken,
		}
	}

	return {
		getQuestionLedgerAddresses,
	}
}
