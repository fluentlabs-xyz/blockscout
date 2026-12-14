# Fluent v11 database upgrade bridge

Branch `v11.3.3-patched` starts directly at upstream `v11.3.3`
(`a031e30cc6a59f50780c4782e4c44704999d69bc`). The Fluent-specific delta from
`v10.2.4` to `v10.2.5-patched` is carried in one Conventional Commit, including
the Node security pins. The application version is 11.3.3.

This intermediate release is needed for existing v10.2.4 databases before
`v12.1.0-patched`. Follow the [database upgrade procedure](FLUENT-DATABASE-UPGRADE.md)
and its read-only preflight query. Keep the existing frontend until the final
v12 backend upgrade. Fresh database installation does not need the bridge.

Upstream's pre-migration version validation is backported so an unfinished v10
primary-key migration is rejected before the v11 schema is changed. The v11
minimum source version and required background-migration rules remain enabled.
Fluent code uses the v11 address, metadata and rollup-queue APIs. The application
supports `CHAIN_TYPE=fluent`; the default build remains available.

The Fluent publication workflow creates branch and immutable commit image tags.
It does not replace `latest`. Publishing this source, building a container and
upgrading the production database are separate operations.

## Local validation

- 28 Explorer tests pass: upgrade rejection/acceptance, the address-ID data
  migration on transaction fixtures, verifier interfaces/fallbacks and bridged
  token price mapping.
- 6 Fluent indexing, validator and contract-code retry tests pass.
- Ordinary, account and bridged-token schema migrations pass on fresh isolated
  PostgreSQL 17.12 databases. The SQL preflight executes read-only successfully.
- Compilation, formatting, normal Credo, the three changed workflows and all
  six Compose variants pass. Credo's existing nonblocking TODO suggestions remain.
- Local runtime is Elixir 1.20.5 / OTP 28; the release Dockerfile retains
  upstream's Elixir 1.19.4 / OTP 27.3.4.6.

These checks exercise stored upgrade states and the v11 data-migration fixture;
they do not establish that an existing production dataset has migrated. A full
container build, image publication and production deployment have not run.
