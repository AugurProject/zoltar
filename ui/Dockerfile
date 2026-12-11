# ---------------------------------------------
# App Setup: Install dependencies and build app
# ---------------------------------------------


FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS common-builder

WORKDIR /source

# Build scripts import shared repository, contract, and UI tooling.
# Copy the complete tool tree before any install hook or generation command.
COPY ./tooling/ /source/tooling/

# Shared package metadata and source for local package resolution
COPY ./shared/tsconfig.base.json ./shared/tsconfig.strict.json /source/shared/
COPY ./shared/core/tsconfig.json /source/shared/core/
COPY ./shared/zoltar/tsconfig.json /source/shared/zoltar/
COPY ./shared/core/ts/ /source/shared/core/ts/
COPY ./shared/zoltar/ts/ /source/shared/zoltar/ts/

# Install root dependencies and build generated shared outputs from tracked source.
COPY package.json bun.lock /source/
COPY augurScan/package.json /source/augurScan/package.json
COPY bots/chaos/package.json /source/bots/chaos/package.json
COPY bots/liquidator/package.json /source/bots/liquidator/package.json
COPY bots/open-oracle-arbitrager/package.json /source/bots/open-oracle-arbitrager/package.json
COPY bots/shared/package.json /source/bots/shared/package.json
COPY shared/core/package.json /source/shared/core/package.json
COPY shared/openOracle/package.json /source/shared/openOracle/package.json
COPY shared/statoblast/package.json /source/shared/statoblast/package.json
COPY shared/trading/package.json /source/shared/trading/package.json
COPY shared/zoltar/package.json /source/shared/zoltar/package.json
COPY solidity/package.json /source/solidity/package.json
COPY ui/coreShared/package.json /source/ui/coreShared/package.json
COPY ui/statoblast/package.json /source/ui/statoblast/package.json
COPY ui/statoblastShared/package.json /source/ui/statoblastShared/package.json
COPY ui/trading/package.json /source/ui/trading/package.json
COPY ui/openoracle/package.json /source/ui/openoracle/package.json
COPY ui/zoltar/package.json /source/ui/zoltar/package.json
COPY ui/zoltarShared/package.json /source/ui/zoltarShared/package.json
RUN bun install --frozen-lockfile
RUN bun ./tooling/repo/build-shared.mts zoltar

# Solidity contracts and TypeScript source
COPY ./solidity/tsconfig.json /source/solidity/tsconfig.json
COPY ./solidity/tsconfig-compile.json /source/solidity/tsconfig-compile.json
# Keep the compiler source set identical to canonical deployment builds.
COPY ./solidity/contracts/ /source/solidity/contracts/
COPY ./solidity/ts/compile.ts ./solidity/ts/compilerSources.ts ./solidity/ts/contractProjects.ts ./solidity/ts/nativeSolc.ts /source/solidity/ts/
COPY ./solidity/ts/abi/ /source/solidity/ts/abi/
RUN mkdir -p /source/ui/coreShared/ts && bun ./tooling/contracts/build-app-contracts.mts zoltar

# Common UI build inputs.
COPY ./docs/mainnet-deployment-addresses.json /source/docs/mainnet-deployment-addresses.json
COPY ./docs/sepolia-deployment-addresses.json /source/docs/sepolia-deployment-addresses.json
COPY ./docs/mainnet-no-deployment-addresses.json /source/docs/mainnet-no-deployment-addresses.json
COPY ./docs/sepolia-no-deployment-addresses.json /source/docs/sepolia-no-deployment-addresses.json
COPY ./ui/tsconfig.base.json /source/ui/tsconfig.base.json
COPY ./ui/coreShared/tsconfig.json /source/ui/coreShared/tsconfig.json
COPY ./ui/coreShared/css/ /source/ui/coreShared/css/
COPY ./ui/coreShared/ts/ /source/ui/coreShared/ts/
RUN cd /source/ui/coreShared && bun x tsc --project tsconfig.json

# Build reusable shared libraries before any dependency-leaf application.
COPY ./ui/zoltarShared/tsconfig.json /source/ui/zoltarShared/tsconfig.json
COPY ./ui/zoltarShared/css/ /source/ui/zoltarShared/css/
COPY ./ui/zoltarShared/ts/ /source/ui/zoltarShared/ts/
RUN cd /source/ui/zoltarShared && bun run build
# Build Zoltar from only its inward dependencies.
FROM common-builder AS zoltar-builder

RUN bun ./tooling/ui/vendor.mts zoltar
COPY ./ui/zoltar/tsconfig.json /source/ui/zoltar/tsconfig.json
COPY ./ui/zoltar/index.html /source/ui/zoltar/index.html
COPY ./ui/zoltar/favicon.svg /source/ui/zoltar/favicon.svg
COPY ./ui/zoltar/ts/ /source/ui/zoltar/ts/
RUN cd /source/ui/zoltar && bun x tsc --project tsconfig.json && bun ../../tooling/ui/production.mts zoltar

# Local runtime images contain only the selected application artifact.
FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS local-runtime-zoltar

WORKDIR /app
COPY --from=zoltar-builder --chown=bun:bun /source/ui/zoltar/dist/ /app/ui/zoltar/
COPY --chown=bun:bun ./tooling/ui/dockerServe.mts /app/tooling/ui/dockerServe.mts
COPY --chown=bun:bun ./tooling/ui/appIds.mts /app/tooling/ui/appIds.mts
USER bun
EXPOSE 8012
ENV UI_APP=zoltar
ENV PORT=8012
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD [ "bun", "-e", "const response = await fetch('http://127.0.0.1:' + (process.env.PORT || '8012') + '/'); process.exit(response.ok ? 0 : 1)" ]
CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]

# Extend the common Zoltar libraries only for downstream applications.
FROM common-builder AS statoblast-dependencies
COPY ./shared/openOracle/tsconfig.json /source/shared/openOracle/
COPY ./shared/statoblast/tsconfig.json /source/shared/statoblast/
COPY ./shared/openOracle/ts/ /source/shared/openOracle/ts/
COPY ./shared/statoblast/ts/ /source/shared/statoblast/ts/
RUN bun ./tooling/repo/build-shared.mts statoblast && bun ./tooling/contracts/build-app-contracts.mts statoblast
COPY ./ui/statoblastShared/tsconfig.json /source/ui/statoblastShared/tsconfig.json
COPY ./ui/statoblastShared/css/ /source/ui/statoblastShared/css/
COPY ./ui/statoblastShared/ts/ /source/ui/statoblastShared/ts/
RUN cd /source/ui/statoblastShared && bun run build

# Build Statoblast as an application leaf.
FROM statoblast-dependencies AS statoblast-builder

RUN bun ./tooling/ui/vendor.mts statoblast
COPY ./ui/statoblast/tsconfig.json /source/ui/statoblast/tsconfig.json
COPY ./ui/statoblast/index.html /source/ui/statoblast/index.html
COPY ./ui/statoblast/favicon.svg /source/ui/statoblast/favicon.svg
COPY ./ui/statoblast/ts/ /source/ui/statoblast/ts/
RUN cd /source/ui/statoblast && bun x tsc --project tsconfig.json && bun ../../tooling/ui/production.mts statoblast

FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS local-runtime-statoblast

WORKDIR /app
COPY --from=statoblast-builder --chown=bun:bun /source/ui/statoblast/dist/ /app/ui/statoblast/
COPY --chown=bun:bun ./tooling/ui/dockerServe.mts /app/tooling/ui/dockerServe.mts
COPY --chown=bun:bun ./tooling/ui/appIds.mts /app/tooling/ui/appIds.mts
USER bun
EXPOSE 8011
ENV UI_APP=statoblast
ENV PORT=8011
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD [ "bun", "-e", "const response = await fetch('http://127.0.0.1:' + (process.env.PORT || '8011') + '/'); process.exit(response.ok ? 0 : 1)" ]
CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]

FROM statoblast-dependencies AS openoracle-builder

RUN bun ./tooling/ui/vendor.mts openoracle
COPY ./ui/openoracle/tsconfig.json /source/ui/openoracle/tsconfig.json
COPY ./ui/openoracle/index.html /source/ui/openoracle/index.html
COPY ./ui/openoracle/favicon.svg /source/ui/openoracle/favicon.svg
COPY ./ui/openoracle/ts/ /source/ui/openoracle/ts/
RUN cd /source/ui/openoracle && bun x tsc --project tsconfig.json && bun ../../tooling/ui/production.mts openoracle

FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS local-runtime-openoracle

WORKDIR /app
COPY --from=openoracle-builder --chown=bun:bun /source/ui/openoracle/dist/ /app/ui/openoracle/
COPY --chown=bun:bun ./tooling/ui/dockerServe.mts /app/tooling/ui/dockerServe.mts
COPY --chown=bun:bun ./tooling/ui/appIds.mts /app/tooling/ui/appIds.mts
USER bun
EXPOSE 4143
ENV UI_APP=openoracle
ENV PORT=4143
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD [ "bun", "-e", "const response = await fetch('http://127.0.0.1:' + (process.env.PORT || '4143') + '/'); process.exit(response.ok ? 0 : 1)" ]
CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]

# Build Trading as an application leaf.
FROM statoblast-dependencies AS trading-builder
COPY ./shared/trading/tsconfig.json /source/shared/trading/
COPY ./shared/trading/ts/ /source/shared/trading/ts/
RUN bun ./tooling/repo/build-shared.mts trading && bun ./tooling/contracts/build-app-contracts.mts trading

COPY ./ui/trading/tsconfig.json /source/ui/trading/tsconfig.json
COPY ./ui/trading/index.html /source/ui/trading/index.html
COPY ./ui/trading/favicon.svg /source/ui/trading/favicon.svg
COPY ./ui/trading/ts/ /source/ui/trading/ts/
COPY ./ui/trading/css/ /source/ui/trading/css/
COPY ./ui/trading/build/ /source/ui/trading/build/
RUN bun ./tooling/ui/vendor.mts trading
RUN cd /source/ui/trading && bun x tsc --project tsconfig.json && bun ../../tooling/ui/production.mts trading

FROM oven/bun:1.4.4-alpine@sha256:4cf82f5686b196504fe119db3fcd9185b191f82ece82c40680e597228ec6070a AS local-runtime-trading

WORKDIR /app
COPY --from=trading-builder --chown=bun:bun /source/ui/trading/dist/ /app/ui/trading/
COPY --chown=bun:bun ./tooling/ui/dockerServe.mts /app/tooling/ui/dockerServe.mts
COPY --chown=bun:bun ./tooling/ui/appIds.mts /app/tooling/ui/appIds.mts
USER bun
EXPOSE 8080
ENV UI_APP=trading
ENV PORT=8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD [ "bun", "-e", "const response = await fetch('http://127.0.0.1:' + (process.env.PORT || '8080') + '/'); process.exit(response.ok ? 0 : 1)" ]
CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]

# The publisher intentionally includes every independently built application.
FROM common-builder AS builder
COPY --from=zoltar-builder /source/ui/zoltar/dist/ /source/ui/zoltar/dist/
COPY --from=statoblast-builder /source/ui/statoblast/dist/ /source/ui/statoblast/dist/
COPY --from=trading-builder /source/ui/trading/dist/ /source/ui/trading/dist/
COPY --from=openoracle-builder /source/ui/openoracle/dist/ /source/ui/openoracle/dist/

# Shared export tree for the release and local publishers.
FROM scratch AS ipfs-export

# Copy only the deployable UI artifacts (excluding node_modules, source files, build tools)
COPY --from=builder /source/ui/zoltar/dist/index.html /export/zoltar/index.html
COPY --from=builder /source/ui/zoltar/dist/favicon.svg /export/zoltar/favicon.svg
COPY --from=builder /source/ui/zoltar/dist/assets/ /export/zoltar/assets/
COPY --from=builder /source/ui/zoltar/dist/css/ /export/zoltar/css/
COPY --from=builder /source/ui/zoltar/dist/vendor/ /export/zoltar/vendor/
COPY --from=builder /source/ui/statoblast/dist/index.html /export/statoblast/index.html
COPY --from=builder /source/ui/statoblast/dist/favicon.svg /export/statoblast/favicon.svg
COPY --from=builder /source/ui/statoblast/dist/assets/ /export/statoblast/assets/
COPY --from=builder /source/ui/statoblast/dist/css/ /export/statoblast/css/
COPY --from=builder /source/ui/statoblast/dist/vendor/ /export/statoblast/vendor/
COPY --from=builder /source/ui/openoracle/dist/index.html /export/openoracle/index.html
COPY --from=builder /source/ui/openoracle/dist/favicon.svg /export/openoracle/favicon.svg
COPY --from=builder /source/ui/openoracle/dist/assets/ /export/openoracle/assets/
COPY --from=builder /source/ui/openoracle/dist/css/ /export/openoracle/css/
COPY --from=builder /source/ui/openoracle/dist/vendor/ /export/openoracle/vendor/
COPY --from=builder /source/ui/trading/dist/index.html /export/trading/index.html
COPY --from=builder /source/ui/trading/dist/favicon.svg /export/trading/favicon.svg
COPY --from=builder /source/ui/trading/dist/core-deployments.json /export/trading/core-deployments.json
COPY --from=builder /source/ui/trading/dist/assets/ /export/trading/assets/
COPY --from=builder /source/ui/trading/dist/css/ /export/trading/css/
COPY --from=builder /source/ui/trading/dist/vendor/ /export/trading/vendor/

# -------------------------------------------------
# Publisher: Upload the production UI to host IPFS
# -------------------------------------------------

# Keep publisher as the final stage so an untargeted docker build produces it.
# Release workflows also select target: publisher explicitly.
FROM ipfs/kubo:v0.25.0@sha256:0c17b91cab8ada485f253e204236b712d0965f3d463cb5b60639ddd2291e7c52 AS ipfs-kubo

# The Windows launcher publishes to an existing host node using this Kubo client.
FROM ipfs-kubo AS local-publisher
COPY --from=ipfs-export /export/ /export/
COPY --chmod=755 ./tooling/ui/docker-local-publisher-entrypoint.sh /publish.sh
HEALTHCHECK NONE
ENTRYPOINT [ "/bin/sh", "/publish.sh" ]

FROM debian:12.6-slim@sha256:39868a6f452462b70cf720a8daff250c63e7342970e749059c105bf7c1e8eeaf AS publisher

# Add curl to the base image (7.88.1-10+deb12u6)
# Add jq to the base image (1.6-2.1)
RUN sed -i 's/URIs/# URIs/g' /etc/apt/sources.list.d/debian.sources && \
	sed -i 's/# http/URIs: http/g' /etc/apt/sources.list.d/debian.sources && \
	apt-get update -o Acquire::Check-Valid-Until=false && apt-get install -y curl=7.88.1-10+deb12u6 jq=1.6-2.1

# Install kubo and initialize ipfs
COPY --from=ipfs-kubo /usr/local/bin/ipfs /usr/local/bin/ipfs

COPY --from=ipfs-export /export/ /export/

RUN ipfs init

# Compute each app root CID with the same options as the upload script.
RUN for app in zoltar statoblast trading openoracle; do \
	ipfs add --cid-version 1 --pin=true --quieter --only-hash --recursive "/export/$app" > "/ipfs_hash_${app}.txt" || exit 1; \
	done

# Print the app CIDs for visibility
RUN cat /ipfs_hash_*.txt

COPY --chmod=755 ./tooling/ui/docker-local-publisher-entrypoint.sh /publish.sh
COPY --chmod=755 ./tooling/ui/docker-publisher-entrypoint.sh /entrypoint.sh

WORKDIR /temp

ENTRYPOINT [ "/entrypoint.sh" ]
