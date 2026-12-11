FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS workspace
WORKDIR /workspace
COPY package.json bun.lock ./
COPY augurScan/package.json ./augurScan/package.json
COPY bots/chaos/package.json ./bots/chaos/package.json
COPY bots/liquidator/package.json ./bots/liquidator/package.json
COPY bots/open-oracle-arbitrager/package.json ./bots/open-oracle-arbitrager/package.json
COPY bots/shared/package.json ./bots/shared/package.json
COPY shared/core/package.json ./shared/core/package.json
COPY shared/openOracle/package.json ./shared/openOracle/package.json
COPY shared/statoblast/package.json ./shared/statoblast/package.json
COPY shared/trading/package.json ./shared/trading/package.json
COPY shared/zoltar/package.json ./shared/zoltar/package.json
COPY solidity/package.json ./solidity/package.json
COPY ui/coreShared/package.json ./ui/coreShared/package.json
COPY ui/statoblast/package.json ./ui/statoblast/package.json
COPY ui/statoblastShared/package.json ./ui/statoblastShared/package.json
COPY ui/trading/package.json ./ui/trading/package.json
COPY ui/zoltar/package.json ./ui/zoltar/package.json
COPY ui/zoltarShared/package.json ./ui/zoltarShared/package.json

FROM workspace AS dependencies
RUN bun install --frozen-lockfile --production --filter @zoltar/augur-scan

FROM workspace AS browser-build
# Shared TypeScript compilation also needs the root workspace's type dependencies.
RUN bun install --frozen-lockfile
# Browser exports resolve to JavaScript; build the shared package from tracked source.
COPY shared/tsconfig.base.json shared/tsconfig.strict.json ./shared/
COPY shared/core/tsconfig.json ./shared/core/tsconfig.json
COPY shared/core/ts ./shared/core/ts
RUN bun run --cwd shared/core build
COPY shared/statoblast/tsconfig.json ./shared/statoblast/tsconfig.json
COPY shared/statoblast/ts ./shared/statoblast/ts
RUN bun run --cwd shared/statoblast build
WORKDIR /workspace/augurScan
COPY augurScan/browser ./browser
COPY augurScan/src/collateral.ts ./src/collateral.ts
COPY augurScan/src/rich-list-limits.ts ./src/rich-list-limits.ts
COPY augurScan/src/timeline-search.ts ./src/timeline-search.ts
COPY augurScan/scripts/build-browser.ts ./scripts/build-browser.ts
COPY augurScan/public ./public
RUN bun run build:browser

FROM workspace AS metadata-build
RUN bun install --frozen-lockfile --filter @zoltar/augur-scan --filter @zoltar/contracts
COPY bots/open-oracle-arbitrager/src/contracts/artifacts.generated.ts ./bots/open-oracle-arbitrager/src/contracts/artifacts.generated.ts
COPY solidity/contracts ./solidity/contracts
COPY solidity/ts/compile.ts ./solidity/ts/compile.ts
COPY solidity/ts/compilerSources.ts ./solidity/ts/compilerSources.ts
COPY solidity/ts/contractProjects.ts ./solidity/ts/contractProjects.ts
COPY solidity/ts/nativeSolc.ts ./solidity/ts/nativeSolc.ts
COPY shared/core/ts ./shared/core/ts
COPY augurScan/scripts ./augurScan/scripts
COPY augurScan/config/dependency-abis.json ./augurScan/config/dependency-abis.json
COPY augurScan/config/dependency-abi-sources.json ./augurScan/config/dependency-abi-sources.json
COPY docs/mainnet-deployment-addresses.json ./docs/mainnet-deployment-addresses.json
COPY docs/sepolia-deployment-addresses.json ./docs/sepolia-deployment-addresses.json
COPY docs/mainnet-no-deployment-addresses.json ./docs/mainnet-no-deployment-addresses.json
COPY docs/sepolia-no-deployment-addresses.json ./docs/sepolia-no-deployment-addresses.json
RUN bun run --cwd augurScan metadata:build

FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS runtime
WORKDIR /workspace
ENV NODE_ENV=production
COPY --from=dependencies /workspace/node_modules ./node_modules
COPY package.json bun.lock ./
COPY augurScan/package.json ./augurScan/
COPY shared/core/package.json ./shared/core/
COPY shared/statoblast/package.json ./shared/statoblast/
COPY --from=dependencies /workspace/augurScan/node_modules ./augurScan/node_modules
COPY --from=dependencies /workspace/shared/core/node_modules ./shared/core/node_modules
COPY --from=dependencies /workspace/shared/statoblast/node_modules ./shared/statoblast/node_modules
COPY augurScan/config ./augurScan/config
COPY --from=metadata-build /workspace/augurScan/config ./augurScan/config
COPY augurScan/schema.sql ./augurScan/schema.sql
COPY --from=browser-build /workspace/augurScan/public ./augurScan/public
COPY augurScan/scripts/verify-compose-source.ts ./augurScan/scripts/verify-compose-source.ts
COPY augurScan/scripts/verify-export-page.ts ./augurScan/scripts/verify-export-page.ts
COPY augurScan/scripts/report-abi-coverage.ts ./augurScan/scripts/report-abi-coverage.ts
COPY augurScan/src ./augurScan/src
COPY shared/core/ts/evm/ ./shared/core/ts/evm/
COPY shared/core/ts/errors/ ./shared/core/ts/errors/
COPY shared/core/ts/math/ ./shared/core/ts/math/
COPY shared/core/ts/monitoring/ ./shared/core/ts/monitoring/
COPY shared/core/ts/deployment/uniswapDeployments.ts ./shared/core/ts/deployment/uniswapDeployments.ts
COPY shared/core/ts/validation/guards.ts ./shared/core/ts/validation/guards.ts
COPY shared/statoblast/ts/initialReport/oracleInitialReport.ts ./shared/statoblast/ts/initialReport/oracleInitialReport.ts
RUN mkdir -p /workspace/augurScan/logs /var/log/augurscan && chown -R bun:bun /workspace/augurScan/logs /var/log/augurscan
USER bun
EXPOSE 3000
HEALTHCHECK --interval=10s --timeout=3s --start-period=15s --retries=5 CMD ["bun", "-e", "const p=process.env.PORT?.trim()||'3000';const r=await fetch('http://127.0.0.1:'+p+'/health/ready');if(!r.ok)process.exit(1)"]
CMD ["bun", "augurScan/src/server.ts"]
