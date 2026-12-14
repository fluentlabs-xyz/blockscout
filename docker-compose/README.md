# Fluent Blockscout Docker Compose

This branch supplies the intermediate backend `v11.3.3-patched`. Keep the
existing frontend during this stage; upgrade it after the v12 backend.
The Fluent backend image is compiled with `CHAIN_TYPE=fluent` and
`BRIDGED_TOKENS_ENABLED=true`; set the same values at runtime. Existing
deployments using the default chain type remain supported by the source.

## Configuration

Copy `.env.template` to `.env`, set the database passwords, and generate
`SECRET_KEY_BASE` with `openssl rand -base64 64`. Set the RPC, chain ID, host,
frontend settings, and optional Fluent bridge/batch indexing variables for the
target network. `envs/common-blockscout.env` lists the backend options and
provides defaults before `.env` overrides them.

The database passwords and URLs must agree. The user operations indexer defaults
to the same Blockscout database password, and its database URL can be overridden
with `USER_OPS_INDEXER__DATABASE__CONNECT__URL`.

```bash
cd docker-compose
cp .env.template .env
# Edit .env before starting.
docker compose config --quiet
docker compose up -d
```

The default stack uses the published Fluent images. To build the backend and NFT
worker from this checkout, run `docker compose up -d --build`. The branch images
are published after the backend and frontend fork publication workflows run;
these new tags must exist before a deployment can pull them.

| Configuration | Purpose |
| --- | --- |
| `docker-compose.yml` | Backend, frontend, databases, and microservices |
| `docker-compose.backend.yml` | Backend and microservices with an external frontend |
| `docker-compose.dev.yml` | Build the backend locally against a host RPC |
| `docker-compose.frontend.yml` | Local backend and microservices for frontend development |
| `docker-compose.test.yml` | PostgreSQL for local backend tests |
| `no-services.yml` | Backend and frontend without the Rust microservices |

Select a variant with `docker compose -f <file> config --quiet` and
`docker compose -f <file> up -d`. The backend-only proxy uses
`proxy/default.conf.backend_only.template`. Its optional frontend CORS allowlist
is configured with `CORS_ALLOWED_ORIGIN_REGEX`.

## Upgrading an existing deployment

This is the intermediate release for an existing v10.2.4 database. Follow the
[staged database upgrade procedure](../FLUENT-DATABASE-UPGRADE.md), complete the
v10 primary-key migration before starting this release, then let its v11
address-ID migration complete before moving to v12.1.0.

Back up both databases before starting the new backend, which applies the
upstream migrations on startup. Keep the existing `.env` credentials and all
database, Redis, and DETS paths. The Compose files retain PostgreSQL 17; upgrade
an older PostgreSQL installation separately rather than opening its data
directory with a different major version.

Stats is pinned to official `v2.19.1`. Versions earlier than `v2.16.0`, including
the old Fluent fork, query internal transaction columns removed by backend v11
and cannot be used with this backend. Other Rust service defaults are pinned to
their stable releases and can be overridden through the existing tag variables.
Review `STATS__FORCE_UPDATE_ON_START` and chart reindexing separately from the
backend database migration.

After startup, check backend health, indexer progress, `/api/v2/config`, stats,
Fluent verification, bridge/batch pages when enabled, and the frontend against
the target chain. `docker compose config --quiet` validates configuration; it
does not exercise migrations or live RPC/indexing.
