defmodule Explorer.Chain.FluentLogsTest do
  use Explorer.DataCase, async: false

  alias Ecto.Adapters.SQL
  alias Explorer.{Chain, PagingOptions, TestHelper}
  alias Explorer.Chain.{BridgedToken, Data, Log, Token}
  alias Explorer.Chain.Cache.BackgroundMigrations
  alias Explorer.Utility.{AddressIdToAddressHash, LogFirstTopic}

  @runtime_upgraded_topic "0x2b9d873d8fe3cc1332bb875ae358b40fd305d1776ebe63cc80bac10fd3cf057b"
  @received_message_topic "0xc5797c3a3c0e6c245576d05b8c3929881b44e1a21fdb4f1b118ede3c009683c5"
  @token_deployed_topic "0xf9a44e6db3fb6e0eb31c4013bda8c662fecef1768dd2412270cc8f8821cbccf3"

  setup do
    set_fill_logs_optimized_fields_migration_started()
    :ok
  end

  for finished? <- [false, true] do
    @migration_finished finished?

    test "runtime upgrades support normalized logs with migration finished=#{finished?}" do
      BackgroundMigrations.set_fill_logs_optimized_fields_finished(@migration_finished)
      address = insert(:address)
      genesis_hash = TestHelper.topic("0x" <> String.duplicate("0", 63) <> "1")
      attrs = [third_topic: genesis_hash]

      {older_log, _older_transaction} =
        insert_normalized_log(address, @runtime_upgraded_topic, runtime_upgrade_data("v1.0.0"), attrs)

      {newer_log, newer_transaction} =
        insert_normalized_log(address, @runtime_upgraded_topic, runtime_upgrade_data("v1.1.0"), attrs)

      insert_normalized_log(insert(:address), @runtime_upgraded_topic, runtime_upgrade_data("ignored"), attrs)

      assert [%{genesis_hash: ^genesis_hash, genesis_version: "v1.1.0", upgrades_count: 2}] =
               Chain.address_to_runtime_upgrades(address.hash)

      assert [log] =
               Chain.runtime_upgrades_by_genesis_hash(address.hash, genesis_hash,
                 paging_options: %PagingOptions{page_size: 1}
               )

      assert log.block_number == newer_log.block_number
      assert log.block.hash == newer_transaction.block_hash
      assert log.transaction_hash == newer_transaction.hash
      assert log.address_hash == address.hash
      assert log.first_topic == TestHelper.topic(@runtime_upgraded_topic)
      assert log.data == newer_log.compressed_data

      assert [log] =
               Chain.runtime_upgrades_by_genesis_hash(address.hash, genesis_hash,
                 paging_options: %PagingOptions{page_size: 1, key: {newer_log.block_number, newer_log.index}}
               )

      assert log.block_number == older_log.block_number
    end

    test "bridge operations support normalized logs with migration finished=#{finished?}" do
      BackgroundMigrations.set_fill_logs_optimized_fields_finished(@migration_finished)
      address = insert(:address)
      data = "0x" <> String.duplicate("0", 64)
      {stored_log, transaction} = insert_normalized_log(address, @received_message_topic, data)
      insert_normalized_log(insert(:address), @received_message_topic, data)

      assert [] == Chain.bridge_operations(address.hash, :deposit)
      assert [log] = Chain.bridge_operations(address.hash, :withdraw)
      assert log.block_number == stored_log.block_number
      assert log.block.hash == transaction.block_hash
      assert log.transaction_hash == transaction.hash
      assert log.address_hash == address.hash
      assert log.first_topic == TestHelper.topic(@received_message_topic)
      assert log.data == stored_log.compressed_data
    end
  end

  test "runtime upgrades combine padded and trimmed genesis topics during migration" do
    address = insert(:address)
    genesis_hash = TestHelper.topic("0x" <> String.duplicate("0", 63) <> "1")

    {older_log, _} =
      insert_normalized_log(address, @runtime_upgraded_topic, runtime_upgrade_data("v1.0.0"), third_topic: genesis_hash)

    SQL.query!(
      Repo,
      "UPDATE logs SET third_topic = $1 WHERE block_number = $2 AND transaction_index = $3 AND index = $4",
      [genesis_hash.bytes, older_log.block_number, older_log.transaction_index, older_log.index]
    )

    insert_normalized_log(address, @runtime_upgraded_topic, runtime_upgrade_data("v1.1.0"), third_topic: genesis_hash)

    assert [%{genesis_hash: ^genesis_hash, genesis_version: "v1.1.0", upgrades_count: 2}] =
             Chain.address_to_runtime_upgrades(address.hash)

    assert [_, _] = Chain.runtime_upgrades_by_genesis_hash(address.hash, genesis_hash)
  end

  if :bridged in Token.__schema__(:fields) do
    test "TokenDeployed identifies bridged tokens using normalized address and topic IDs" do
      BackgroundMigrations.set_fill_logs_optimized_fields_finished(true)
      deployer = insert(:address)
      foreign_token = insert(:address)
      token = insert(:token)
      original_config = Application.get_env(:explorer, BridgedToken)

      Application.put_env(:explorer, BridgedToken,
        enabled: true,
        token_deployer: to_string(deployer.hash),
        token_deployer_source_chain_id: "sepolia"
      )

      on_exit(fn -> Application.put_env(:explorer, BridgedToken, original_config) end)

      insert_normalized_log(deployer, @token_deployed_topic, "0x",
        second_topic: address_topic(foreign_token.hash),
        third_topic: address_topic(token.contract_address_hash)
      )

      assert :ok = BridgedToken.fetch_omni_bridged_tokens_metadata([token.contract_address_hash])
      assert Repo.get!(Token, token.contract_address_hash).bridged

      assert %BridgedToken{foreign_token_contract_address_hash: foreign_hash, foreign_chain_id: chain_id} =
               Repo.get!(BridgedToken, token.contract_address_hash)

      assert foreign_hash == foreign_token.hash
      assert Decimal.equal?(chain_id, 11_155_111)
    end
  end

  defp insert_normalized_log(address, first_topic, data, attrs \\ []) do
    transaction = :transaction |> insert() |> with_block(status: :ok)
    address_mapping = AddressIdToAddressHash.find_or_create(address.hash)
    first_topic_mapping = first_topic |> TestHelper.topic() |> LogFirstTopic.find_or_create()
    {:ok, compressed_data} = Data.cast(data)

    log =
      %Log{
        address_id: address_mapping.address_id,
        first_topic_id: first_topic_mapping.id,
        compressed_data: compressed_data,
        block_number: transaction.block_number,
        transaction_index: transaction.index,
        index: 0
      }
      |> struct(attrs)
      |> Repo.insert!()

    assert is_nil(log.address_hash)
    assert is_nil(log.first_topic)
    assert is_nil(log.data)
    assert is_nil(log.block_hash)
    assert is_nil(log.transaction_hash)
    {log, transaction}
  end

  defp runtime_upgrade_data(version) do
    padding = rem(32 - rem(byte_size(version), 32), 32)
    version_hex = Base.encode16(version <> :binary.copy(<<0>>, padding), case: :lower)
    "0x" <> word(32) <> word(64) <> word(1) <> word(byte_size(version)) <> version_hex
  end

  defp address_topic(hash),
    do: TestHelper.topic("0x" <> String.duplicate("0", 24) <> String.trim_leading(to_string(hash), "0x"))

  defp word(value), do: value |> Integer.to_string(16) |> String.pad_leading(64, "0")
end
