# Fluent upgrade to Blockscout v12.1.0

## Existing database upgrade sequence

Existing v10.2.4 databases require `v11.3.3-patched` before `v12.1.0-patched`.
Complete the v10 primary-key migration before v11, then keep the v11 application
running until `fill_internal_transactions_address_ids` is `completed` and its
stored backend version is updated. A direct v10-to-v12 upgrade is rejected.
Follow the [staged database upgrade procedure](FLUENT-DATABASE-UPGRADE.md), which
includes a read-only preflight query. Fresh-database validation below does not
validate an existing-database upgrade or its background migration completion.

## Source history

- Backend branch: `v12.1.0-patched`, based directly on stable tag `v12.1.0`.
- Fluent changes: the complete delta from upstream `v12.0.3` to
  `v12.0.3-patched` (`75aca948c0043544e5426c258410eb3847a005a3`),
  including its Node security update, squashed into one Conventional Commit.
- The previous port includes the cumulative fork changes from the actual
  v10.2.4 upstream base: bridge/batch indexing, runtime upgrades, contract
  verification, Solidity verifier fallback, bridged token prices and monitoring.
- Frontend target: `v2.13.1-patched`, based on stable `v2.13.1`.
- Release builds retain upstream Elixir 1.20.5 and Erlang/OTP 29.1.2.
  The Fluent publication workflow, CI matrix and Compose defaults target the
  new branch and versions.

## Compatibility changes

Fluent endpoints use v12's `paginate_list/3`, honor the requested page size,
and return cursors without `items_count`. The `/api/v2/fluent/*` routes and
response fields are retained. Runtime upgrade version strings are correctly
described as strings in the OpenAPI schema.

Fluent runtime/bridge queries and bridged-token detection support normalized
v12 log address/topic IDs and compressed payloads while the database background
migration is running and after it finishes. Fluent indexers use the new L1 RPC
and reorg queue APIs. Reorg handling clears completion metadata before dropping
the block fields used to identify the affected operations.

`CHAIN_TYPE=fluent` is now a supported build/runtime target, with its contract
schema and L1 cache enabled. The source still supports the previous default
chain build. Publication and test workflows target the new patched branch;
the Fluent CI matrix includes bridged tokens both enabled and disabled.

See [Docker Compose instructions](docker-compose/README.md) for exact image
tags, environment settings, persistence, database migrations, and deployment
checks. Backend v12 also changes other public APIs; consumers outside this
frontend should review the [official v12 API migration guide](https://docs.blockscout.com/blockscout-v12-0-0-api-updates-and-breaking-changes).

## blockscout-rs review

The Rust checkout remains on `feat/fluent-verifier`: its fork tip is `9d679ca6`,
with the separate concurrent Node security commit `5ecc4d67` preserved locally.
Upstream services have independent release tags, so there is no
single stable monorepo version to use as an upgrade target.

**Required for this backend:** use official stats **v2.16.0 or newer** (the
Compose stack pins **v2.19.1**). The old fork's stats SQL queries internal
transaction columns removed by backend v11. Upstream commit `4604fb8f` replaces
those queries. Frontend v2.12 requires stats **v2.19.1 or newer**, so the pin
satisfies both applications. The Fluent verifier HTTP request/response contract remains
compatible; a monorepo merge is unnecessary to consume official service images.

The Rust review identified separate verifier work:

1. Align and test the parser against current Fluent bytecode. The verifier
   pins `rwasm` 0.4.3 and defaults to Rust 1.92.0; current Fluent builds need
   compatibility fixtures for their actual runtime and compiler versions.
2. Replace unchecked `RwasmModule::new` on RPC bytecode with checked parsing
   and a typed error for empty, malformed, or EVM bytecode.
3. Enforce the configured archive size and job timeout limits in the request
   and compilation paths; these settings are currently only validated.
4. Clean up compiler containers on failure as well as success.
5. When upgrading that fork, reconcile its Fluent publication workflow with
   upstream's changed reusable Docker workflow and choose explicit image tags.

These are existing Rust issues; this backend migration does not silently
change the verifier protocol or its compiled-bytecode format.

## v12.1.0 validation

- 14 upgrade-guard regressions pass, including rejection of v10.2.4 and an
  unfinished v11 migration, and acceptance of a completed v11.3.3 upgrade stage.
- Compiles with `--warnings-as-errors` for `CHAIN_TYPE=fluent` and bridged tokens enabled.
- Fresh ordinary, account and bridged-token database migrations pass on isolated PostgreSQL 17.12.
- 64 selected regression cases pass in separate test processes: 29 Explorer,
  9 Indexer and 26 API/cursor tests. They cover normalized Fluent logs, bridge
  reorgs, contract-code retries, verifier fallback, token prices, API schemas
  and pagination.
- The complete formatter check and normal `mix credo` check pass.
- All six retained Compose variants pass configuration validation with fixture
  values and service env-file resolution disabled.
- Local runtime: Elixir 1.20.5 on OTP 28. Release Dockerfiles retain upstream
  OTP 29.1.2; a container build and live deployment are separate checks.

## Earlier v12.0.3 validation

Local validation uses Elixir 1.20.4 on the host's Erlang/OTP 28 and an isolated
PostgreSQL 17 database. All ordinary and Fluent migrations apply successfully.
The release Dockerfile retains upstream's pinned Erlang/OTP image.

The Fluent build with bridged tokens enabled passes 78 selected tests:

- 29 Explorer cases, including normalized and mixed-format event logs, token
  discovery, compiler-version loading, fallback verification, and token prices.
- 9 Indexer cases, including event decoding, L1/L2 reorgs, the queue API,
  contract-code retries, and the static validator override.
- 26 API and cursor cases, including Fluent Rust metadata checked against the
  generated OpenAPI response schema.
- 14 verification API cases, including real Solidity compilation, changed
  bytecode reverification, and mocked Vyper verification.

One upstream Vyper integration case downloads and executes a Linux binary; it
is excluded on this macOS host. The full upstream test suite is not claimed.

The default chain build with bridged tokens disabled compiles with
`--warnings-as-errors` and passes 62 focused tests (28 Explorer, 9 Indexer,
25 API/cursor cases). The final Fluent build also passes compilation with
warnings treated as errors, the complete formatter check, and the normal
`mix credo` CI check. Compose configuration checks pass for all six retained
variants; Nginx configuration tests pass for all five proxy variants. The Rust
Fluent verifier passes 9 unit tests, one startup/health test, formatting, and
Clippy with warnings denied.

Production database migration, real-chain RPC/indexing, image publication, and
deployment require separate verification against the target environment.
