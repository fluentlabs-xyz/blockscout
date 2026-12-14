# Existing Fluent database: v10.2.4 to v12.1.0

Use this sequence for each existing mainnet or testnet database:

```text
v10.2.4 -> v11.3.3-patched -> v12.1.0-patched
```

A fresh database can start directly on v12.1.0. An existing v10 database cannot:
v12 requires a stored backend version of at least 11.0.2 and completed v11
background migrations. The version error occurs before schema migrations in the
v12 startup command. Elixir deprecation warnings do not cause this rejection.

## 1. Complete the v10 migration

Stop the rejected v12 backend and other backend writers. Take restorable snapshots
of the explorer, account and bridged-token databases, and retain the exact image
and configuration of the previous deployment. Keep the existing database
credentials, chain settings, Redis and DETS storage paths and PostgreSQL major
version throughout this procedure.

Run the read-only preflight against the explorer database used by that deployment:

```sh
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/fluent-upgrade-preflight.sql
```

Before starting v11, the stored version must be `10.2.3` or later and
`heavy_indexes_create_internal_transactions_pkey` must have status `completed`.
If that row is missing or incomplete, run the previous v10.2.4 backend image
until its background migrations finish, then stop it and take a new snapshot.
Do not run v10 and v11 writers together.

## 2. Run the Fluent v11 bridge

The bridge source is branch `v11.3.3-patched`, based on upstream `v11.3.3` with
the Fluent patch. Its publication workflow builds the branch image and immutable
commit tag; it does not replace the shared `latest` tag. The branch and image
must be published before another machine can deploy them.

For a local build, check out the bridge branch and run:

```sh
docker build -f docker/Dockerfile --build-arg CHAIN_TYPE=fluent --build-arg BRIDGED_TOKENS_ENABLED=true --build-arg RELEASE_VERSION=11.3.3 --build-arg BLOCKSCOUT_VERSION=v11.3.3 -t ghcr.io/fluentlabs-xyz/blockscout:v11.3.3-patched .
```

Deploy that exact image using the existing database and network configuration.
Keep the previous frontend during this intermediate step. Start the backend in
`APPLICATION_MODE=all` or `APPLICATION_MODE=indexer`, so its background migrators
and version updater run. A migration-only command or API-only instance cannot
complete this step. Keep the version guard enabled.

Run the read-only preflight again. Wait until both are true:

- `current_backend_version` is `11.3.3`.
- `fill_internal_transactions_address_ids` has status `completed`.

An absent row or any other status means the upgrade is not ready. Follow the
backend logs while the application remains running. Schema migrations finishing
or HTTP health becoming ready is insufficient: this data migration runs in the
background. There is no fixed safe waiting period.

Stats must use an official compatible image: the Compose pin is `2.19.1`.
The old Fluent stats fork queries internal-transaction columns removed in v11.

## 3. Start v12.1.0

Stop all v11 backend writers and take another restorable snapshot. Deploy
`ghcr.io/fluentlabs-xyz/blockscout:v12.1.0-patched` with the same databases and
configuration. Its startup guard must pass before applying v12 schema migrations.
Then deploy frontend `v2.13.1-patched` and check indexing, stats, Fluent endpoints
and contract verification against the target network.

Do not change `constants.current_backend_version`, forge migration statuses or
disable validation to skip a stage. After schema or data migrations have run,
rollback requires restoring the matching database snapshot and old images;
restarting an older image against the upgraded database is not a rollback.

These are deployment steps. Local compilation, tests and fresh-database migration
checks do not establish that a production database has completed either stage.

Sources: [v12 upgrade guard](https://github.com/blockscout/blockscout/blob/v12.1.0/apps/explorer/lib/explorer/utility/version_upgrade.ex),
[v11 upgrade guard](https://github.com/blockscout/blockscout/blob/v11.3.3/apps/explorer/lib/explorer/utility/version_upgrade.ex)
and [v11 address-ID migration](https://github.com/blockscout/blockscout/blob/v11.3.3/apps/explorer/lib/explorer/migrator/fill_internal_transactions_address_ids.ex).
