defmodule Indexer.Fetcher.Fluent.BridgeReorgTest do
  use Explorer.DataCase, async: false

  alias Explorer.Chain.Fluent.Bridge
  alias Indexer.Fetcher.Fluent.{BridgeL1, BridgeL2}
  alias Indexer.RollupReorgMonitorQueue

  @moduletag :capture_log
  @completion_fields [:completion_kind, :successful_call, :rollback_block_number, :return_data]
  @origin_fields [
    :nonce,
    :sender_address_hash,
    :target_address_hash,
    :amount,
    :fee,
    :chain_id,
    :valid_until_block_number,
    :source_block_number
  ]
  @l1_fields [:l1_transaction_hash, :l1_block_number, :l1_timestamp]
  @l2_fields [:l2_transaction_hash, :l2_block_number, :l2_timestamp]

  test "L1 reorg resets withdrawal completion while preserving the L2 origin" do
    withdrawal = insert_operation(:withdrawal)
    deposit = insert_operation(:deposit)
    older = insert_operation(:withdrawal, l1_block_number: 99)
    l1_only = insert_operation(:deposit, l2_transaction_hash: nil, l2_block_number: nil, l2_timestamp: nil)

    BridgeL1.reorg_handle(100)

    reverted_withdrawal = reload(withdrawal)
    assert_nil_fields(reverted_withdrawal, @l1_fields ++ @completion_fields)

    assert Map.take(reverted_withdrawal, @l2_fields ++ @origin_fields) ==
             Map.take(withdrawal, @l2_fields ++ @origin_fields)

    reverted_deposit = reload(deposit)
    assert_nil_fields(reverted_deposit, @l1_fields)

    assert Map.take(reverted_deposit, @l2_fields ++ @completion_fields ++ @origin_fields) ==
             Map.take(deposit, @l2_fields ++ @completion_fields ++ @origin_fields)

    assert reload(older) == older
    assert reload(l1_only) == nil
  end

  test "L2 reorg resets deposit completion while preserving the L1 origin" do
    deposit = insert_operation(:deposit)
    withdrawal = insert_operation(:withdrawal)
    older = insert_operation(:deposit, l2_block_number: 199)
    l2_only = insert_operation(:withdrawal, l1_transaction_hash: nil, l1_block_number: nil, l1_timestamp: nil)

    BridgeL2.reorg_handle(200)

    reverted_deposit = reload(deposit)
    assert_nil_fields(reverted_deposit, @l2_fields ++ @completion_fields)
    assert Map.take(reverted_deposit, @l1_fields ++ @origin_fields) == Map.take(deposit, @l1_fields ++ @origin_fields)

    reverted_withdrawal = reload(withdrawal)
    assert_nil_fields(reverted_withdrawal, @l2_fields)

    assert Map.take(reverted_withdrawal, @l1_fields ++ @completion_fields ++ @origin_fields) ==
             Map.take(withdrawal, @l1_fields ++ @completion_fields ++ @origin_fields)

    assert reload(older) == older
    assert reload(l2_only) == nil
    assert RollupReorgMonitorQueue.pop(BridgeL2) == 200
  end

  defp insert_operation(type, attrs \\ []) do
    %Bridge{
      type: type,
      message_hash: build(:transaction).hash,
      nonce: 42,
      sender_address_hash: build(:address).hash,
      target_address_hash: build(:address).hash,
      amount: Decimal.new(100),
      fee: Decimal.new(1),
      chain_id: Decimal.new(20994),
      valid_until_block_number: 500,
      source_block_number: 50,
      l1_transaction_hash: build(:transaction).hash,
      l1_block_number: 100,
      l1_timestamp: DateTime.utc_now(),
      l2_transaction_hash: build(:transaction).hash,
      l2_block_number: 200,
      l2_timestamp: DateTime.utc_now(),
      completion_kind: :received_message,
      successful_call: true,
      rollback_block_number: 300,
      return_data: <<1, 2, 3>>
    }
    |> struct(attrs)
    |> Repo.insert!()
  end

  defp reload(operation), do: Repo.get_by(Bridge, type: operation.type, message_hash: operation.message_hash)

  defp assert_nil_fields(operation, fields) do
    for field <- fields do
      assert Map.fetch!(operation, field) == nil
    end
  end
end
