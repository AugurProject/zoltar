export const chaosUniswapV3RouterAbi = [
	{ type: 'function', name: 'factory', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'address' }] },
	{ type: 'function', name: 'WETH9', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'address' }] },
	{
		type: 'function',
		name: 'exactInputSingle',
		stateMutability: 'payable',
		inputs: [
			{
				name: 'params',
				type: 'tuple',
				components: [
					{ name: 'tokenIn', type: 'address' },
					{ name: 'tokenOut', type: 'address' },
					{ name: 'fee', type: 'uint24' },
					{ name: 'recipient', type: 'address' },
					{ name: 'deadline', type: 'uint256' },
					{ name: 'amountIn', type: 'uint256' },
					{ name: 'amountOutMinimum', type: 'uint256' },
					{ name: 'sqrtPriceLimitX96', type: 'uint160' },
				],
			},
		],
		outputs: [{ name: 'amountOut', type: 'uint256' }],
	},
] as const

export const chaosUniswapV3FeesAbi = [
	{ type: 'function', name: 'feeGrowthGlobal0X128', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'uint256' }] },
	{ type: 'function', name: 'feeGrowthGlobal1X128', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'uint256' }] },
	{
		type: 'function',
		name: 'ticks',
		stateMutability: 'view',
		inputs: [{ name: 'tick', type: 'int24' }],
		outputs: [
			{ name: 'liquidityGross', type: 'uint128' },
			{ name: 'liquidityNet', type: 'int128' },
			{ name: 'feeGrowthOutside0X128', type: 'uint256' },
			{ name: 'feeGrowthOutside1X128', type: 'uint256' },
			{ name: 'tickCumulativeOutside', type: 'int56' },
			{ name: 'secondsPerLiquidityOutsideX128', type: 'uint160' },
			{ name: 'secondsOutside', type: 'uint32' },
			{ name: 'initialized', type: 'bool' },
		],
	},
] as const

// The canonical Uniswap V3 factory and pool surface genesis seeding and discovery call. Uniswap deploys these
// contracts, so their ABI is declared here rather than compiled from protocol Solidity.
export const genesisUniswapV3FactoryAbi = [
	{
		type: 'function',
		name: 'createPool',
		stateMutability: 'nonpayable',
		inputs: [
			{ name: 'tokenA', type: 'address', internalType: 'address' },
			{ name: 'tokenB', type: 'address', internalType: 'address' },
			{ name: 'fee', type: 'uint24', internalType: 'uint24' },
		],
		outputs: [{ name: 'pool', type: 'address', internalType: 'address' }],
	},
	{
		type: 'function',
		name: 'getPool',
		stateMutability: 'view',
		inputs: [
			{ name: 'tokenA', type: 'address', internalType: 'address' },
			{ name: 'tokenB', type: 'address', internalType: 'address' },
			{ name: 'fee', type: 'uint24', internalType: 'uint24' },
		],
		outputs: [{ name: 'pool', type: 'address', internalType: 'address' }],
	},
] as const

export const genesisUniswapV3PoolStateAbi = [
	{ type: 'function', name: 'factory', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'address', internalType: 'address' }] },
	{ type: 'function', name: 'fee', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'uint24', internalType: 'uint24' }] },
	{ type: 'function', name: 'initialize', stateMutability: 'nonpayable', inputs: [{ name: 'sqrtPriceX96', type: 'uint160', internalType: 'uint160' }], outputs: [] },
	{ type: 'function', name: 'liquidity', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'uint128', internalType: 'uint128' }] },
	{
		type: 'function',
		name: 'slot0',
		stateMutability: 'view',
		inputs: [],
		outputs: [
			{ name: 'sqrtPriceX96', type: 'uint160', internalType: 'uint160' },
			{ name: 'tick', type: 'int24', internalType: 'int24' },
			{ name: 'observationIndex', type: 'uint16', internalType: 'uint16' },
			{ name: 'observationCardinality', type: 'uint16', internalType: 'uint16' },
			{ name: 'observationCardinalityNext', type: 'uint16', internalType: 'uint16' },
			{ name: 'feeProtocol', type: 'uint8', internalType: 'uint8' },
			{ name: 'unlocked', type: 'bool', internalType: 'bool' },
		],
	},
	{ type: 'function', name: 'token0', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'address', internalType: 'address' }] },
	{ type: 'function', name: 'token1', stateMutability: 'view', inputs: [], outputs: [{ name: '', type: 'address', internalType: 'address' }] },
] as const
