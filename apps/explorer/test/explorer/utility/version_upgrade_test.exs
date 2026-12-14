# SPDX-License-Identifier: LicenseRef-Blockscout
defmodule Explorer.Utility.VersionUpgradeTest do
  use Explorer.DataCase, async: false

  alias Explorer.Application.Constants
  alias Explorer.Migrator.HeavyDbIndexOperation.UpdateInternalTransactionsPrimaryKey
  alias Explorer.Migrator.MigrationStatus
  alias Explorer.Utility.VersionUpgrade

  setup do
    initial = Application.get_env(:explorer, VersionUpgrade, []) || []
    Application.put_env(:explorer, VersionUpgrade, Keyword.merge(initial, enabled: true))
    on_exit(fn -> Application.put_env(:explorer, VersionUpgrade, initial) end)
    :ok
  end

  test "rejects an unsupported source version before migrations" do
    Constants.insert_current_backend_version("10.2.2")
    MigrationStatus.set_status(UpdateInternalTransactionsPrimaryKey.migration_name(), "completed")

    assert_raise RuntimeError, ~r/allowed only from version 10.2.3/, fn ->
      VersionUpgrade.validate_before_migrations()
    end

    assert Constants.get_current_backend_version() == "10.2.2"
  end

  test "requires the v10 primary-key migration even when another migration is complete" do
    Constants.insert_current_backend_version("10.2.4")
    MigrationStatus.set_status(UpdateInternalTransactionsPrimaryKey.migration_name(), "started")
    MigrationStatus.set_status("fill_internal_transactions_address_ids", "completed")

    assert_raise RuntimeError, ~r/required migrations are not completed/, fn ->
      VersionUpgrade.validate_before_migrations()
    end

    assert Constants.get_current_backend_version() == "10.2.4"
  end

  test "accepts v10.2.4 after the primary-key migration completes" do
    Constants.insert_current_backend_version("10.2.4")
    MigrationStatus.set_status(UpdateInternalTransactionsPrimaryKey.migration_name(), "completed")

    assert :ok == VersionUpgrade.validate_before_migrations()
    assert Constants.get_current_backend_version() == "10.2.4"
  end

  test "accepts an empty database without a stored backend version" do
    Repo.delete_all(Constants)
    assert :ok == VersionUpgrade.validate_before_migrations()
  end
end
