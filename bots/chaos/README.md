# Zoltar chaos bot

The chaos bot is a long-running operator that exercises the Zoltar, Statoblast, OpenOracle, and trading ecosystem with real, permissionless transactions. It discovers what its dedicated account can currently do, waits a newly randomized delay from the configured 1–60 minute range, chooses one eligible operation, and executes its durable workflow.

ETH-funded and wrapped-collateral purchases reserve 1% above the quoted purchase fee for inclusion-time checkpoints. This allowance stays inside the configured total spend limit; it does not increase the mint principal.

## Safety at a glance

- The shipped configuration starts **paused**, in **dry-run**, with no private key or configured RPC.
- The bot cannot acquire its initial ETH or REP. Use a dedicated signer and fund only assets and positions you are prepared to risk.
- Each live step is rediscovered and simulated against a quorum-agreed block before signing. This avoids knowingly submitted reverts, but concurrent transactions, provider faults, and reorganizations mean success can never be guaranteed.
- Irreversible operations are disabled by default. Deadline-bound operations and prepared oracle sponsorship require private submission.
- Signed bytes and workflow progress are persisted before broadcast. Never delete runtime state to bypass a pending transaction or partial workflow.

## Launch safely

### 1. Install and create a private configuration

From the repository root, install once, then work from `bots/chaos`:

```sh
bun install --frozen-lockfile
cd bots/chaos
install -d -m 700 .state
cp config/operator.example.json .state/operator.json
chmod 600 .state/operator.json
```

The default template is intentionally unconfigured, paused, dry, and keyless. The Sepolia and custom-chain placeholder files are parser-tested shape references only: replace their `.invalid` RPC and relay URLs before connecting.

### 2. Create a dedicated signer and budget it

Create the signer outside this repository and derive its address independently. Do not fund it yet. Set a total account-risk budget that covers:

- native ETH for gas, payable calls, the retained ETH reserve, and one workflow's maximum ETH principal;
- REP for each universe you intend to exercise, the retained REP reserve, and one workflow's maximum REP principal;
- optional shares or LP tokens for the operation families you want to cover.

Workflow caps reset after each workflow, so repeated runs can spend more than one cap over the bot's lifetime. The account's holdings are the true risk envelope. Never reuse an account that holds assets you are unwilling to lose.

### 3. Configure the stopped, keyless bot

Replace the inert configuration with the appropriate shape while the bot is stopped:

```sh
# Sepolia
cp config/operator.configured-placeholder.json .state/operator.json

# Or a custom EVM chain
cp config/operator.custom-chain-placeholder.json .state/operator.json
chmod 600 .state/operator.json
```

Replace every placeholder RPC and relay URL. Keep `paused: true` and `runtime.execute: false`, and choose a new unused `runtime.stateFile` for a new chain, deployment, or signer. Direct bot and Compose restarts retain a pinned deployment; the [Windows launchers](#windows-launchers) instead select the latest contracts. An unrecognized operated profile fails closed; see [network and deployment profile](./OPERATOR_REFERENCE.md#network-and-deployment-profile). Never repoint an operated state path at another identity; preserve its main file and companion stores together.

Live execution with the recommended `connectivity.rpcQuorum: 2` requires the primary reader and at least two independent quorum-reader origins; `connectivity.rpcQuorum: 1` runs live against a single trusted reader. Keep `runtime.protocolStartBlock` at `"0"` unless you have verified the earliest relevant deployment or escalation event. Configure authenticated private relays before enabling deadline-bound operations. The [network and deployment profile](./OPERATOR_REFERENCE.md#network-and-deployment-profile) and [RPC and submission configuration](./OPERATOR_REFERENCE.md#rpc-and-submission-configuration) are the canonical sources for exact fields, graph checks, reader limits, custom-chain requirements, and relay rules.

With every operator for this state stopped, run the early bootstrap check:

```sh
bun run doctor
```

At this keyless, dry stage, `doctor` validates the configuration, network, public transaction-submission method, deployment, and any durable state already present. Because no signer is configured, it does **not** validate signer inventory or funding and does **not** acquire a signer-scoped lock. Private submission capability cannot pass keylessly because its relay evidence must authenticate the configured signer. Missing core scan deployments produce a waiting result and allow the dashboard to start with operations unavailable. Funding and graph readiness remain unchecked until those contracts exist. A pass means the keyless public-mode bootstrap is coherent; it is not signer-aware live readiness. The full stopped preflight for a saved signer comes in step 6.

### 4. Start paused and dry

Keep `paused: true` and `runtime.execute: false`, then validate and run:

```sh
(
  set -eu
  bun run typecheck
  bun run test
  exec bun run run
)
```

Leave that command running, then open <http://127.0.0.1:4193>. Settings is grouped into setup steps with a jump bar:

1. **Connect**: chain and RPCs.
2. **Execution policy**: risk gates, reserves, timing, and ecosystems. Choose operations individually in the **Operation catalog**.
3. **Go live**: transaction signer and execution mode.
4. **Complete configuration**: all remaining fields, including contract addresses, discovery limits, submission, and runtime.

The complete editor loads automatically on Settings; its JSON mode also supports adding or removing optional fields. Save it while paused to validate and restart the bot paused with live execution off. Changing the dashboard binding or disabling it disconnects the page; reconnect at the configured address when enabled.

Load the private key through the write-only **Transaction signer** control under Go live. Leaving **remember** off keeps it only in process memory; enabling it saves the key in the owner-only configuration.

While paused and dry, verify that the displayed wallet address exactly matches the independently derived address. Only then fund it within the budget from step 2. Confirm the ETH, WETH, and universe-specific REP inventory on Overview. To replace the address, pause and load the intended key through Transaction signer. The bot automatically preserves the old configuration and complete state unit, selects a new state file, and restarts paused with live execution off. Old funds and positions remain with the old signer. Pending transactions must finish recovery before switching identities. Memory-only keys remain in memory across this internal restart and are still omitted from saved configurations. Never delete state to work around signer scoping.

Keep the dashboard loopback-only or place it behind an access-controlled encrypted SSH tunnel. `/healthz`, `/readyz`, and `/metrics` report liveness and execution readiness without authentication. Use the dashboard as the only configuration writer while the process runs. See [configuration and durable state](./OPERATOR_REFERENCE.md#configuration-and-durable-state) for the exact endpoint and mutation guarantees.

### 5. Finish discovery and prove a dry canary

Wait for topology, protocol-event, carried-deposit, and signer-scoped inventory discovery to finish. Transactions remain blocked while required coverage is incomplete. Before continuing, verify:

1. the intended chain, deployment graph, and reader quorum are healthy;
2. the signer and ETH/WETH/REP inventory are exact;
3. Operation catalog shows all four ecosystems and explains each eligibility decision;
4. Ecosystem state contains the expected pools, universes, reports, auctions, and trading pairs;
5. Recovery has no unresolved transaction, workflow, obligation, or safety blocker.

Treat any discovery warning as an execution stop. Raise only supported resident limits while paused, then wait for a complete warning-free rescan; never bypass a fixed envelope or discard proof state. The [discovery and cache safety envelopes](./OPERATOR_REFERENCE.md#discovery-and-cache-safety-envelopes) own the exact warning meanings and limits.

Resume once with `runtime.execute: false` and the shipped empty selectable allowlist. Confirm that lifecycle scanning continues but no random novelty is selected, then pause. Add one or a few exact low-risk selectable IDs from Operation catalog—for example `open-oracle.weth.wrap`—and observe several dry randomized selections. Every selection must remain inside that canary set. Pause before changing live controls and inspect the durable countdown, because an elapsed wait can become due immediately on resume.

The [scheduler and execution controls](./OPERATOR_REFERENCE.md#scheduler-and-execution-controls) define the exact allowlist, reserve, risk-gate, deadline, and retry semantics. [Operation coverage](./OPERATOR_REFERENCE.md#operation-coverage) owns the complete mutation classification.

### 6. Perform the signer-aware live preflight

Pause first. Take a stopped encrypted backup of the complete `.state` unit, then configure conservative positive ETH and REP reserves, principal and gas caps, the proven canary allowlist, and any required private relay. Keep both high-risk gates (`strategy.allowHighRiskOperations` and `strategy.allowIrreversibleOperations`) off. The [configuration keys](./OPERATOR_REFERENCE.md#configuration-keys) table lists every field. The signer persistence choice determines the safe preflight:

- **Saved signer:** enable live execution while paused through the **Execution mode** panel under Go live, whose readiness checklist (pause, signer, chain and RPC health, quorum RPCs, reserve policy, canonical scan, live inventory, delivery) must hold before the switch unlocks; stop the process, and run `bun run doctor` against that persisted live-capable configuration. It must pass the [stopped preflight checks](./OPERATOR_REFERENCE.md#launch-preflight). Restart paused. Before resuming, inspect the readiness report and require every check except the intentional pause to pass; this is where complete signer-scoped scan readiness is established. Reverify the signer, pending nonce, active workflow, index status, and safety-pause latch.
- **Memory-only signer:** stopping drops the key, so a stopped `doctor` becomes keyless and cannot prove signer funding or signer-lock ownership. Loading the funded signer into the paused process acquires its signer-scoped lock. Enable live execution through the loopback-only dashboard's **Execution mode** panel; that path retains the lock and rejects the change unless signer-scoped discovery is complete and the full configured ETH, REP, and gas funding envelope is available. The saved configuration is forced back to paused, keyless dry-run form, so a restart cannot execute. Before resuming, require every readiness check except the intentional pause to pass.

After resume, `/readyz` returns HTTP 200 only while the bot is ready and idle. Require its named `submission` check to pass. Private mode supports only the official Flashbots relay matching the selected mainnet or Sepolia chain, or a loopback test relay; the [RPC and submission reference](./OPERATOR_REFERENCE.md#rpc-and-submission-configuration) owns the exact non-broadcasting control sequence and responses. A generic parser or gateway error is not sufficient evidence. Submission evidence is timestamped after the checks complete and refreshed at the final signing and broadcast boundaries; the bot refuses to sign or submit if it expires during the intervening anchor and nonce checks.

If due work starts immediately, the `recovery` check intentionally returns 503 while a transaction, workflow, lifecycle obligation, or automatic retry is active. Match that named blocker to the work shown in Overview and Recovery; do not interrupt healthy in-flight work merely to restore 200. Pause for any other failed readiness check or an unexplained recovery blocker.

Do not assume resume creates a fresh wait: due random work or lifecycle recovery may start immediately. Observe successful included receipt and semantic evidence for each canary family before pausing to expand the allowlist. Keep high-risk and irreversible gates off until each affected operation has been reviewed and tested on an isolated deployment.

## Operate and recover

Monitor readiness, the durable countdown, signer inventory, active workflow, obligations, recent activity on Overview, and Recovery. If a dashboard mutation loses its response, reload and compare the current revision and state; never repeat it blindly. If the bot reports an indeterminate commit, stop and reconcile the owner configuration and runtime state before any further mutation.

A pending nonce blocks novelty until its canonical result is known. Use only the audited replacement, cancellation, retry, or abandonment controls in Recovery. Never replay a confirmed prerequisite or manually edit a workflow. A durable safety pause survives restart; correct the cause, inspect its audit entry, and resume deliberately. Exact recovery proofs, retry timing, inclusion, and reorganization rollback are defined in [scheduler and execution controls](./OPERATOR_REFERENCE.md#scheduler-and-execution-controls).

For a consistent backup or restore:

1. pause and wait for the dashboard mutation to finish;
2. stop every process or container using the state and signer;
3. copy the complete `.state` directory or named volume as one unit to owner-restricted encrypted storage;
4. restore only while stopped, repair the service UID/GID and owner-only permissions, then start paused;
5. verify signer, pending nonce, workflow, index, readiness, and safety-pause state before resume.

State may contain a remembered key, signed transactions, and credentialed endpoints. Never move only one sidecar, delete corruption, or stage a backup in shared storage. See [configuration and durable state](./OPERATOR_REFERENCE.md#configuration-and-durable-state) for the canonical state-unit inventory and recovery boundaries.

### Drain & Retire a deployment

Drain & Retire is a durable, restart-safe retirement workflow for one deployment profile. It is different from pause: pause stops signing, while drain stops new random exposure but continues pending-transaction recovery, partial-workflow cleanup, matured lifecycle obligations, claims, withdrawals, redemptions, allowance revocation, and asset recovery. A safety pause always overrides drain. `SIGINT` and `SIGTERM` retain their normal graceful-boundary behavior.

While the bot is running, use the dashboard for every action below. Stop the same bot before using the CLI so it can acquire the exclusive state lock. Requesting a drain requires a signer key saved in settings. Status, cancellation and residual acceptance use the local retirement journal. Restart the bot after the command.

| Launcher | Stop first | Command prefix | Restart afterwards |
| --- | --- | --- | --- |
| Direct Bun | Stop the process | `bun run run --` | `bun run run` |
| Compose | `docker compose stop chaos` | `docker compose run --rm --no-deps chaos bun src/cli/run.ts` | `docker compose start chaos` |
| Archived deployment | `docker stop zoltar-chaos-retirement` | `docker compose run -e ZOLTAR_CHAOS_CONFIG=.state/operator.json.retired-ARCHIVE_ID.json --rm --no-deps chaos bun src/cli/run.ts` | Rerun `retirement.bat ARCHIVE_ID`; see [Windows launchers](#windows-launchers) |

The Compose prefix runs the command against the container's state volume. Append one of these argument sets to the prefix:

| Action | Arguments | Notes |
| --- | --- | --- |
| Request drain | `--drain 0xSigner --confirm "DRAIN profile:id TO 0xSigner"` | The exact confirmation contains the active profile and configured signer address. Recovered ETH and REP go to that signer wallet. The command saves the request and exits. |
| Show status | `--retirement-status` | Read-only. |
| Cancel drain | `--cancel-drain --confirm "CANCEL DRAIN"` | Unavailable once the first retirement WETH unwrap begins. |
| Accept residuals | `--accept-residuals "$target_id" --reason "Reviewed current residuals and accepted replacement." --confirm "ACCEPT RESIDUALS FOR $target_id"` | See below. |
| Register a V3 position | `--register-v3-position '<json>' --confirm "REGISTER V3 profile:id"` | See below. |

A drain request accepts three optional flags: `--migrate-existing-claims`, `--exit-unmatched-shares=<maximum-loss-bps>` or `--exit-unmatched-shares <maximum-loss-bps>` (an integer from `0` through `10000`), and `--exit-after-completion`. Any other or repeated argument rejects the request without saving it. For a Compose deployment that should stay stopped after completion, set the chaos service restart policy to `restart: "no"` and recreate the service before requesting the drain. Its default `unless-stopped` policy restarts a clean exit.

For example, with direct Bun:

```sh
bun run run -- --drain 0xSigner --confirm "DRAIN profile:id TO 0xSigner"
```

**Residuals.** If retirement reports `drained-with-residuals`, review the completion evidence and residual list before accepting replacement for the shown target deployment ID. That `factory:v1:` ID binds both the target core profile and its Uniswap factory, and it differs from the archive ID; copy the full target ID printed by the Windows retirement launcher’s status check.

```sh
target_id='factory:v1:…'
bun run run -- --accept-residuals "$target_id" --reason "Reviewed current residuals and accepted replacement." --confirm "ACCEPT RESIDUALS FOR $target_id"
```

**Legacy Uniswap V3 positions.** If retirement flags a V3 position whose ownership and coordinates you can verify, register it in the dashboard or with the CLI:

```sh
bun run run -- --register-v3-position '{"owner":"0x…","pool":"0x…","token0":"0x…","token1":"0x…","fee":3000,"tickLower":-120,"tickUpper":120,"workflowId":"receipt:0x…"}' --confirm "REGISTER V3 profile:id"
```

Recovery may spend existing shares or REP when a claim requires it; the default launcher policy does not enable claim-linked migration. For the exact claim catalog, proof requirements, and residual categories, see [drain and retirement controls](./OPERATOR_REFERENCE.md#drain-and-retirement-controls).

For safe testnet redeployment, drain the old profile, review any residuals, preserve the owner-only state and completion proof, and configure a distinct state file for the new profile.

## Run with Docker

Compose requires `runtime.uiPort` to remain 4193, matching its internal port mapping and health probe. To use a different listener port, run the bot outside Compose or update the mapping, probe, and `ZOLTAR_BOT_COMPOSE_UI_PORT` together.

The Compose service runs as a non-root user, binds the dashboard to `127.0.0.1:4193`, and persists `.state` in the private `chaos-state` volume.

```sh
docker network inspect zoltar >/dev/null 2>&1 || docker network create zoltar
docker volume create zoltar-bot-signer-locks >/dev/null
docker compose up --build -d
docker compose logs --tail 100 chaos
```

The [shared bot guide](../README.md) owns the behaviour this service has in common with the other bots: the [signer lock](../README.md#signer-lock) and its `zoltar-bot-signer-locks` volume, and the [environment variables](../README.md#environment-variables), including `ZOLTAR_BOT_RPC_QUORUM`, `SCAN_BLOCK_TIME_MS`, and `ZOLTAR_CHAOS_CONFIG`. The chaos dashboard has no password; see [dashboard access](../README.md#dashboard-access) and [configuration and durable state](./OPERATOR_REFERENCE.md#configuration-and-durable-state).

First boot copies the safe paused, dry, keyless template. Stop the service and complete steps 3–6 before live use.

The image's default `bun run run` command automatically runs the stopped preflight when the persisted configuration is live-capable:

- Startup aborts on failed state, signer, or network checks.
- Normal operation also requires the configured ETH and REP trading inventory. An active retirement may restart after those balances have been depleted; it still needs ETH to pay for any remaining recovery transactions.
- Missing core scan deployments instead allow startup in the waiting state; deployment-graph and funding readiness remain incomplete until the contracts exist.
- An alternate container command does not receive that automatic gate, so run `bun src/cli/doctor.ts --if-live-capable` before any alternate operator launcher.

Do not copy a remembered key through an ordinary host directory; provision the protected volume through a secret manager.

For the keyless first-boot edit, export only the safe template to a protected Linux directory, choose a new state path and replace every placeholder, then restore its ownership in the volume:

```sh
install -d -m 700 .state
docker compose stop chaos
docker compose cp chaos:/app/bots/chaos/.state/operator.json ./.state/operator.json
```

Edit `.state/operator.json` while it remains paused, dry, and keyless, then copy it back:

```sh
chmod 600 .state/operator.json
docker compose cp ./.state/operator.json chaos:/app/bots/chaos/.state/operator.json
docker compose run --rm --no-deps --user root --entrypoint sh chaos -c 'chown bun:bun /app/bots/chaos/.state/operator.json && chmod 600 /app/bots/chaos/.state/operator.json'
docker compose run --rm --no-deps chaos bun run doctor
docker compose start chaos
```

After loading or remembering a signer, make changes only through the loopback-only dashboard. For a saved-signer live preflight, pause and stop the service, run the same one-off `doctor` command, then restart paused and complete step 6's readiness checks.

This section owns the container-specific ownership guidance; the [configuration and durable state reference](./OPERATOR_REFERENCE.md#configuration-and-durable-state) owns the underlying state-unit and launch-gate invariants.

## Windows launchers

Two batch files wrap the Compose service. Neither fetches repository updates.

| Command | What it does |
| --- | --- |
| `start.bat` | Stops the chaos containers, rebuilds from the local checkout, selects the latest contracts in the built manifest, runs the launch gate when the configuration is live-capable, and restarts with logs in the console. |
| `start.bat doctor` | Rebuilds and runs only the stopped-process launch preflight against the saved current profile. |
| `retirement.bat` | Lists archived deployment IDs and their retirement status. |
| `retirement.bat ARCHIVE_ID` | Stops the current service and retires one archived deployment at the same dashboard address, without replacing the current configuration. |

**Switching deployments with `start.bat`.** Unlike a direct Bun or Compose restart, which retains the pinned deployment, `start.bat` selects the latest contract addresses immediately. When the deployment changes, it saves an owner-only configuration archive beside `.state/operator.json`, preserves the old journal and companion stores, and selects a new state file. Repeated starts on the same deployment reuse its state. It does not request retirement and does not transfer anything: old funds and positions remain on the old contracts until explicitly retired.

**Retiring an archive with `retirement.bat ARCHIVE_ID`.**

- The archived configuration must permit unpaused live execution with a configured signer and RPC connectivity. If it does not, edit `.state/operator.json.retired-ARCHIVE_ID.json` inside the protected volume before retrying, keeping its deployment pin and state path unchanged.
- A new drain recovers assets to that signer and unwraps WETH using the default retirement policies, without unmatched-share exit or claim migration. An active drain retains its saved policies. If the archived drain was cancelled, the launcher explicitly requests a new one.
- Inspect the dashboard Retirement panel for blockers and use `docker logs zoltar-chaos-retirement` for runtime errors.
- The launcher checks completion every minute. Review residuals in the dashboard, then accept them for the target deployment ID printed by the launcher’s status check; this ID differs from the archive ID.
- Completion must be canonical and finalized using the archive's configured RPC quorum before the launcher stops retirement and restarts the current service. Keep the window open so it can do so.
- Closing the window leaves the detached retirement container running; rerun `retirement.bat ARCHIVE_ID` to resume monitoring.
- Run `start.bat` at any time to stop retirement and return to the latest contracts, preserving retirement progress in the archive's journal.

## Coverage and dashboard fixture

The bot covers permissionless Zoltar, Statoblast, OpenOracle, and Trading workflows. The dashboard shows current runtime eligibility; [operation coverage](./OPERATOR_REFERENCE.md#operation-coverage) is the canonical supported-family table.

To inspect the UI without a chain or key:

```sh
bun ./scripts/serve-dashboard-fixture.mts
```

Pass a scenario name to change the state shown: `baseline` (the default), `safety-recovery` for the pre-scan inventory, partial-workflow recovery, and safety-pause presentation, or `private-relay-ready` and `private-relay-blocked` for the private-submission states. The fixture listens on port `4193` unless `DASHBOARD_FIXTURE_PORT` is set. `bun ./scripts/capture-dashboard-qa.mts` records ignored desktop (`1440x900`) and mobile (`390x844`) evidence under `.state/qa`; it uses the Chromium at `CHROMIUM_PATH`, or `/usr/bin/chromium` by default.

## Development

`bun run check` runs typecheck, lint, tests, and the format check; `bun run typecheck`, `bun run lint`, `bun run test`, and `bun run format:check` run the individual steps.
