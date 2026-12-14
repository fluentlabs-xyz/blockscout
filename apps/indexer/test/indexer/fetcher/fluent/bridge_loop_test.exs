defmodule Indexer.Fetcher.Fluent.BridgeLoopTest do
  use ExUnit.Case, async: false

  import Mox

  alias Indexer.Fetcher.Fluent.{Bridge, BridgeL2}
  alias Indexer.RollupReorgMonitorQueue

  setup :verify_on_exit!

  test "a queued L2 reorg stops the current scan and rewinds the next block" do
    original_config = Application.get_env(:indexer, Indexer.Fetcher.Fluent)
    Application.put_env(:indexer, Indexer.Fetcher.Fluent, l2_eth_get_logs_range_size: 1)

    on_exit(fn ->
      if is_nil(original_config) do
        Application.delete_env(:indexer, Indexer.Fetcher.Fluent)
      else
        Application.put_env(:indexer, Indexer.Fetcher.Fluent, original_config)
      end
    end)

    Process.register(self(), BridgeL2)
    assert RollupReorgMonitorQueue.pop(BridgeL2) == nil
    assert RollupReorgMonitorQueue.push(1, BridgeL2)

    EthereumJSONRPC.Mox
    |> expect(:json_rpc, fn %{method: "eth_getLogs", params: [filter]}, _options ->
      assert filter.fromBlock == "0x1"
      assert filter.toBlock == "0x1"
      {:ok, []}
    end)
    |> expect(:json_rpc, fn [%{id: id, method: "eth_getBlockByNumber", params: ["latest", false]}], _options ->
      {:ok, [%{id: id, result: rpc_block()}]}
    end)

    state = %{
      block_check_interval: 60_000,
      bridge_contract: "0x0000000000000000000000000000000000000001",
      json_rpc_named_arguments: [transport: EthereumJSONRPC.Mox, transport_options: []],
      start_block: 1,
      end_block: 2
    }

    assert {:noreply, %{start_block: 1, end_block: 2}} = Bridge.loop(BridgeL2, state)
    assert RollupReorgMonitorQueue.pop(BridgeL2) == nil
    assert_receive :continue
  end

  defp rpc_block do
    hash = "0x" <> String.duplicate("0", 64)

    %{
      "number" => "0x2",
      "hash" => hash,
      "parentHash" => hash,
      "miner" => "0x" <> String.duplicate("0", 40),
      "difficulty" => "0x0",
      "totalDifficulty" => "0x0",
      "extraData" => "0x",
      "gasLimit" => "0x1",
      "gasUsed" => "0x0",
      "logsBloom" => "0x",
      "receiptsRoot" => hash,
      "stateRoot" => hash,
      "transactionsRoot" => hash,
      "size" => "0x0",
      "timestamp" => "0x0",
      "baseFeePerGas" => "0x0",
      "transactions" => [],
      "uncles" => []
    }
  end
end
