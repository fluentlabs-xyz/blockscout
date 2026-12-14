# SPDX-License-Identifier: LicenseRef-Blockscout
defmodule BlockScoutWeb.API.V2.AddressView do
  use BlockScoutWeb, :view
  use Utils.CompileTimeEnvHelper, chain_identity: [:explorer, :chain_identity]

  import BlockScoutWeb.Account.AuthController, only: [current_user: 1]

  alias BlockScoutWeb.{AddressContractView, AddressView}
  alias BlockScoutWeb.API.V2.{ApiView, Helper, TokenView}
  alias Explorer.Account.WatchlistAddress
  alias Explorer.{Chain, Market}
  alias Explorer.Chain.Address
  alias Explorer.Chain.Address.Counters
  alias Explorer.Chain.Token.Instance

  @api_true [api?: true]
  @bridge_sent_message_topic_hash "0x" <>
                                    Base.encode16(
                                      ExKeccak.hash_256(
                                        "SentMessage(address,address,uint256,uint256,uint256,uint256,uint256,bytes32,bytes)"
                                      ),
                                      case: :lower
                                    )

  @bridge_legacy_sent_message_topic_hash "0x" <>
                                           Base.encode16(
                                             ExKeccak.hash_256(
                                               "SentMessage(address,address,uint256,uint256,uint256,uint256,bytes32,bytes)"
                                             ),
                                             case: :lower
                                           )

  @bridge_received_message_topic_hash "0x" <>
                                        Base.encode16(
                                          ExKeccak.hash_256("ReceivedMessage(bytes32,bool,bytes)"),
                                          case: :lower
                                        )

  @bridge_rollback_message_topic_hash "0x" <>
                                        Base.encode16(
                                          ExKeccak.hash_256("RollbackMessage(bytes32,uint256)"),
                                          case: :lower
                                        )

  @bridge_retried_failed_message_topic_hash "0x" <>
                                              Base.encode16(
                                                ExKeccak.hash_256("RetriedFailedMessage(bytes32,bool,bytes)"),
                                                case: :lower
                                              )

  @bridge_received_message_rollback_topic_hash "0x" <>
                                                 Base.encode16(
                                                   ExKeccak.hash_256("ReceivedMessageRollback(bytes32,bool,bytes)"),
                                                   case: :lower
                                                 )

  def render("message.json", assigns) do
    ApiView.render("message.json", assigns)
  end

  def render("address.json", %{address: address, conn: conn}) do
    prepare_address(address, conn)
  end

  def render("token_balances.json", %{token_balances: token_balances}) do
    Enum.map(token_balances, &prepare_token_balance/1)
  end

  def render("coin_balance.json", %{coin_balance: coin_balance}) do
    prepare_coin_balance_history_entry(coin_balance)
  end

  def render("coin_balances.json", %{coin_balances: coin_balances, next_page_params: next_page_params}) do
    %{"items" => Enum.map(coin_balances, &prepare_coin_balance_history_entry/1), "next_page_params" => next_page_params}
  end

  def render("coin_balances_by_day.json", %{coin_balances_by_day: coin_balances_by_day}) do
    %{
      :items => Enum.map(coin_balances_by_day, &prepare_coin_balance_history_by_day_entry/1),
      :days =>
        Application.get_env(:block_scout_web, BlockScoutWeb.Chain.Address.CoinBalance)[:coin_balance_history_days]
    }
  end

  def render("tokens.json", %{tokens: tokens, next_page_params: next_page_params}) do
    %{"items" => Enum.map(tokens, &prepare_token_balance(&1, true)), "next_page_params" => next_page_params}
  end

  def render("addresses.json", %{
        addresses: addresses,
        next_page_params: next_page_params,
        exchange_rate: exchange_rate,
        total_supply: total_supply
      }) do
    %{
      items: Enum.map(addresses, &prepare_address_for_list/1),
      next_page_params: next_page_params,
      exchange_rate: exchange_rate.fiat_value,
      total_supply: total_supply && to_string(total_supply)
    }
  end

  def render("nft_list.json", %{token_instances: token_instances, token: token, next_page_params: next_page_params}) do
    %{
      "items" =>
        Enum.map(token_instances, fn nft ->
          nft
          |> prepare_nft(token)
          |> Map.delete("token")
        end),
      "next_page_params" => next_page_params
    }
  end

  def render("nft_list.json", %{token_instances: token_instances, next_page_params: next_page_params}) do
    %{"items" => Enum.map(token_instances, &prepare_nft(&1)), "next_page_params" => next_page_params}
  end

  def render("nft_collections.json", %{collections: nft_collections, next_page_params: next_page_params}) do
    %{"items" => Enum.map(nft_collections, &prepare_nft_collection(&1)), "next_page_params" => next_page_params}
  end

  def render("runtime_upgrades.json", %{runtime_upgrades: runtime_upgrades}) do
    %{"items" => Enum.map(runtime_upgrades, &prepare_runtime_upgrade/1)}
  end

  def render("runtime_upgrade_logs.json", %{logs: logs, next_page_params: next_page_params}) do
    %{
      "items" => Enum.map(logs, &prepare_runtime_upgrade_log/1),
      "next_page_params" => next_page_params
    }
  end

  def render("bridge_operation_logs.json", %{logs: logs, next_page_params: next_page_params}) do
    %{
      "items" => Enum.map(logs, &prepare_bridge_operation_log/1),
      "next_page_params" => next_page_params
    }
  end

  @doc """
  Prepares an address for display in the addresses list.

  ## Parameters
    - address: Address struct containing:
      - `:hash` - address hash
      - `:fetched_coin_balance` - current coin balance
      - `:transactions_count` - number of transactions

  ## Returns
    - Map containing:
      - `:hash` - address hash
      - `:coin_balance` - current coin balance value
      - `:transactions_count` - number of transactions as string
      - Additional address info fields from Helper.address_with_info/4
  """
  @spec prepare_address_for_list(Address.t()) :: map()
  def prepare_address_for_list(address) do
    nil
    |> Helper.address_with_info(address, address.hash, true)
    |> Map.put(:transactions_count, to_string(address.transactions_count))
    |> Map.put(:coin_balance, if(address.fetched_coin_balance, do: address.fetched_coin_balance.value))
  end

  @spec prepare_address(Address.t(), Plug.Conn.t()) :: map()
  defp prepare_address(address, conn) do
    base_info = Helper.address_with_info(conn, address, address.hash, true)

    balance = address.fetched_coin_balance && address.fetched_coin_balance.value
    exchange_rate = Market.get_coin_exchange_rate().fiat_value

    creation_transaction = Address.creation_transaction(address)
    creator_hash = creation_transaction && creation_transaction.from_address_hash
    creation_transaction_hash = creator_hash && AddressView.transaction_hash(address)
    token = address.token && TokenView.render("token.json", %{token: address.token})

    existence_checks = Counters.address_existence_checks(address.hash, @api_true)

    extended_info =
      Map.merge(base_info, %{
        "creator_address_hash" => creator_hash && Address.checksum(creator_hash),
        "creation_transaction_hash" => creation_transaction_hash,
        "creation_status" => creation_status(address),
        "token" => token,
        "coin_balance" => balance,
        "exchange_rate" => exchange_rate,
        "block_number_balance_updated_at" => address.fetched_coin_balance_block_number,
        "has_validated_blocks" => existence_checks.has_validated_blocks,
        "has_logs" => existence_checks.has_logs,
        "has_tokens" => existence_checks.has_tokens,
        "has_token_transfers" => existence_checks.has_token_transfers,
        "watchlist_address_id" => WatchlistAddress.select_watchlist_address_id(get_watchlist_id(conn), address.hash),
        "has_beacon_chain_withdrawals" => existence_checks.has_beacon_chain_withdrawals
      })

    extended_info
    |> chain_type_fields(%{
      address: address,
      creation_transaction_from_address: creation_transaction && creation_transaction.from_address
    })
  end

  @spec prepare_token_balance(Chain.Address.TokenBalance.t(), boolean()) :: map()
  defp prepare_token_balance(token_balance, fetch_token_instance? \\ false) do
    %{
      "value" => token_balance.value,
      "token" => TokenView.render("token.json", %{token: token_balance.token}),
      "token_id" => token_balance.token_id,
      "token_instance" =>
        if(fetch_token_instance? && token_balance.token_id,
          do:
            fetch_and_render_token_instance(
              token_balance.token_id,
              token_balance.token,
              token_balance.address_hash,
              token_balance
            )
        )
    }
  end

  def prepare_coin_balance_history_entry(coin_balance) do
    %{
      "transaction_hash" => coin_balance.transaction_hash,
      "block_number" => coin_balance.block_number,
      "delta" => coin_balance.delta,
      "value" => coin_balance.value,
      "block_timestamp" => coin_balance.block_timestamp
    }
  end

  def prepare_coin_balance_history_by_day_entry(coin_balance_by_day) do
    %{
      "date" => coin_balance_by_day.date,
      "value" => coin_balance_by_day.value
    }
  end

  defp prepare_runtime_upgrade(runtime_upgrade) do
    %{
      "genesis_hash" => to_string(runtime_upgrade.genesis_hash),
      "genesis_version" => runtime_upgrade.genesis_version,
      "upgrades_count" => runtime_upgrade.upgrades_count
    }
  end

  defp prepare_runtime_upgrade_log(log) do
    %{
      "transaction_hash" => log.transaction_hash,
      "block_number" => log.block_number,
      "log_index" => log.index,
      "block_timestamp" => log.block && log.block.timestamp,
      "target_address_hash" => decode_topic_address(log.second_topic),
      "genesis_hash" => log.third_topic && to_string(log.third_topic),
      "genesis_version" => decode_runtime_upgrade_genesis_version(log.data),
      "code_hash" => decode_runtime_upgrade_code_hash(log.data)
    }
  end

  defp prepare_bridge_operation_log(log) do
    event = bridge_event(log.first_topic)
    operation = bridge_operation(event)

    base = %{
      "transaction_hash" => log.transaction_hash,
      "block_number" => log.block_number,
      "log_index" => log.index,
      "block_timestamp" => log.block && log.block.timestamp,
      "bridge_address" => log.address_hash && to_string(log.address_hash),
      "event" => event,
      "operation" => operation,
      "sender_address_hash" => nil,
      "target_address_hash" => nil,
      "value" => nil,
      "fee" => nil,
      "chain_id" => nil,
      "valid_until_block_number" => nil,
      "source_block_number" => nil,
      "nonce" => nil,
      "message_hash" => nil,
      "successful_call" => nil,
      "rollback_block_number" => nil,
      "message_data" => nil,
      "return_data" => nil
    }

    case event do
      "sent_message" ->
        sent_message = decode_bridge_sent_message(log.data)

        Map.merge(base, %{
          "sender_address_hash" => decode_topic_address(log.second_topic),
          "target_address_hash" => decode_topic_address(log.third_topic),
          "value" => sent_message.value,
          "fee" => sent_message.fee,
          "chain_id" => sent_message.chain_id,
          "valid_until_block_number" => sent_message.valid_until_block_number,
          "source_block_number" => sent_message.source_block_number,
          "nonce" => sent_message.nonce,
          "message_hash" => sent_message.message_hash,
          "message_data" => sent_message.message_data
        })

      "received_message" ->
        received_message = decode_bridge_received_message(log.data)

        Map.merge(base, %{
          "message_hash" => received_message.message_hash,
          "successful_call" => received_message.successful_call,
          "return_data" => received_message.return_data
        })

      "rollback_message" ->
        rollback_message = decode_bridge_rollback_message(log.data)

        Map.merge(base, %{
          "message_hash" => rollback_message.message_hash,
          "rollback_block_number" => rollback_message.rollback_block_number
        })

      "retried_failed_message" ->
        retried_failed_message = decode_bridge_received_message(log.data)

        Map.merge(base, %{
          "message_hash" => retried_failed_message.message_hash,
          "successful_call" => retried_failed_message.successful_call,
          "return_data" => retried_failed_message.return_data
        })

      "received_message_rollback" ->
        received_message_rollback = decode_bridge_received_message(log.data)

        Map.merge(base, %{
          "message_hash" => received_message_rollback.message_hash,
          "successful_call" => received_message_rollback.successful_call,
          "return_data" => received_message_rollback.return_data
        })

      _ ->
        base
    end
  end

  defp bridge_event(@bridge_sent_message_topic_hash), do: "sent_message"
  defp bridge_event(@bridge_legacy_sent_message_topic_hash), do: "sent_message"
  defp bridge_event(@bridge_received_message_topic_hash), do: "received_message"
  defp bridge_event(@bridge_rollback_message_topic_hash), do: "rollback_message"
  defp bridge_event(@bridge_retried_failed_message_topic_hash), do: "retried_failed_message"
  defp bridge_event(@bridge_received_message_rollback_topic_hash), do: "received_message_rollback"
  defp bridge_event(_), do: nil

  defp bridge_operation("sent_message"), do: "deposit"
  defp bridge_operation("received_message"), do: "withdraw"
  defp bridge_operation("rollback_message"), do: "withdraw"
  defp bridge_operation("retried_failed_message"), do: "withdraw"
  defp bridge_operation("received_message_rollback"), do: "withdraw"
  defp bridge_operation(_), do: nil

  defp decode_topic_address(nil), do: nil

  defp decode_topic_address(topic) do
    with "0x" <> full_hash <- to_string(topic),
         true <- byte_size(full_hash) == 64,
         address_hex <- binary_part(full_hash, 24, 40),
         {:ok, address_hash} <- Chain.string_to_address_hash("0x" <> address_hex) do
      to_string(address_hash)
    else
      _ -> nil
    end
  end

  defp decode_runtime_upgrade_genesis_version(%Chain.Data{bytes: bytes}) when is_binary(bytes) do
    if byte_size(bytes) < 32 do
      nil
    else
      tuple_offset = decode_word(bytes, 0)

      decode_tuple_genesis_version(bytes, tuple_offset) ||
        decode_dynamic_string(bytes, 0) ||
        decode_dynamic_string(bytes, tuple_offset)
    end
  end

  defp decode_runtime_upgrade_genesis_version(_), do: nil

  defp decode_runtime_upgrade_code_hash(%Chain.Data{bytes: bytes}) when is_binary(bytes) do
    with true <- byte_size(bytes) >= 64,
         tuple_offset <- decode_word(bytes, 0),
         true <- is_integer(tuple_offset) and tuple_offset >= 0,
         true <- tuple_offset + 64 <= byte_size(bytes),
         code_hash_bytes <- binary_part(bytes, tuple_offset + 32, 32) do
      "0x" <> Base.encode16(code_hash_bytes, case: :lower)
    else
      _ -> nil
    end
  end

  defp decode_runtime_upgrade_code_hash(_), do: nil

  defp decode_tuple_genesis_version(bytes, tuple_offset) do
    with true <- is_integer(tuple_offset) and tuple_offset >= 0,
         true <- tuple_offset + 64 <= byte_size(bytes),
         string_relative_offset <- decode_word(bytes, tuple_offset),
         true <- is_integer(string_relative_offset),
         string_length_offset <- tuple_offset + string_relative_offset,
         true <- string_length_offset + 32 <= byte_size(bytes),
         string_length <- decode_word(bytes, string_length_offset),
         true <- is_integer(string_length) and string_length >= 0,
         string_offset <- string_length_offset + 32,
         true <- string_offset + string_length <= byte_size(bytes),
         string_binary <- binary_part(bytes, string_offset, string_length),
         true <- String.valid?(string_binary) do
      string_binary
    else
      _ -> nil
    end
  end

  defp decode_dynamic_string(bytes, head_offset) do
    with true <- is_integer(head_offset) and head_offset >= 0,
         true <- head_offset + 32 <= byte_size(bytes),
         string_offset <- decode_word(bytes, head_offset),
         true <- is_integer(string_offset),
         length_offset <- head_offset + string_offset,
         true <- length_offset + 32 <= byte_size(bytes),
         string_length <- decode_word(bytes, length_offset),
         true <- is_integer(string_length) and string_length >= 0,
         string_offset <- length_offset + 32,
         true <- string_offset + string_length <= byte_size(bytes),
         string_binary <- binary_part(bytes, string_offset, string_length),
         true <- String.valid?(string_binary) do
      string_binary
    else
      _ -> nil
    end
  end

  defp decode_word(bytes, offset) do
    bytes
    |> binary_part(offset, 32)
    |> :binary.decode_unsigned()
  end

  defp decode_bridge_sent_message(%Chain.Data{bytes: bytes}) when is_binary(bytes) do
    cond do
      byte_size(bytes) >= 224 ->
        %{
          value: decode_word(bytes, 0),
          fee: decode_word(bytes, 32),
          chain_id: decode_word(bytes, 64),
          valid_until_block_number: decode_word(bytes, 96),
          source_block_number: decode_word(bytes, 96),
          nonce: decode_word(bytes, 128),
          message_hash: decode_word_as_hash(bytes, 160),
          message_data: decode_dynamic_bytes_as_hex(bytes, 192)
        }

      byte_size(bytes) >= 192 ->
        source_block_number = decode_word(bytes, 64)

        %{
          value: decode_word(bytes, 0),
          fee: nil,
          chain_id: decode_word(bytes, 32),
          valid_until_block_number: source_block_number,
          source_block_number: source_block_number,
          nonce: decode_word(bytes, 96),
          message_hash: decode_word_as_hash(bytes, 128),
          message_data: decode_dynamic_bytes_as_hex(bytes, 160)
        }

      true ->
        %{
          value: nil,
          fee: nil,
          chain_id: nil,
          valid_until_block_number: nil,
          source_block_number: nil,
          nonce: nil,
          message_hash: nil,
          message_data: nil
        }
    end
  end

  defp decode_bridge_sent_message(_),
    do: %{
      value: nil,
      fee: nil,
      chain_id: nil,
      valid_until_block_number: nil,
      source_block_number: nil,
      nonce: nil,
      message_hash: nil,
      message_data: nil
    }

  defp decode_bridge_received_message(%Chain.Data{bytes: bytes}) when is_binary(bytes) do
    if byte_size(bytes) >= 96 do
      %{
        message_hash: decode_word_as_hash(bytes, 0),
        successful_call: decode_word(bytes, 32) == 1,
        return_data: decode_dynamic_bytes_as_hex(bytes, 64)
      }
    else
      %{message_hash: nil, successful_call: nil, return_data: nil}
    end
  end

  defp decode_bridge_received_message(_), do: %{message_hash: nil, successful_call: nil, return_data: nil}

  defp decode_bridge_rollback_message(%Chain.Data{bytes: bytes}) when is_binary(bytes) do
    if byte_size(bytes) >= 64 do
      %{
        message_hash: decode_word_as_hash(bytes, 0),
        rollback_block_number: decode_word(bytes, 32)
      }
    else
      %{message_hash: nil, rollback_block_number: nil}
    end
  end

  defp decode_bridge_rollback_message(_), do: %{message_hash: nil, rollback_block_number: nil}

  defp decode_dynamic_bytes_as_hex(bytes, head_offset) do
    with true <- is_integer(head_offset) and head_offset >= 0,
         true <- head_offset + 32 <= byte_size(bytes),
         relative_offset <- decode_word(bytes, head_offset),
         true <- is_integer(relative_offset) and relative_offset >= 0,
         length_offset <- head_offset + relative_offset,
         true <- length_offset + 32 <= byte_size(bytes),
         data_length <- decode_word(bytes, length_offset),
         true <- is_integer(data_length) and data_length >= 0,
         data_offset <- length_offset + 32,
         true <- data_offset + data_length <= byte_size(bytes),
         data <- binary_part(bytes, data_offset, data_length) do
      "0x" <> Base.encode16(data, case: :lower)
    else
      _ -> nil
    end
  end

  defp decode_word_as_hash(bytes, offset) do
    with true <- is_integer(offset) and offset >= 0,
         true <- offset + 32 <= byte_size(bytes) do
      "0x" <> Base.encode16(binary_part(bytes, offset, 32), case: :lower)
    else
      _ -> nil
    end
  end

  def get_watchlist_id(conn) do
    case current_user(conn) do
      %{watchlist_id: wl_id} ->
        wl_id

      _ ->
        nil
    end
  end

  defp prepare_nft(nft) do
    prepare_nft(nft, nft.token)
  end

  defp prepare_nft(nft, token) do
    Map.merge(
      %{"token_type" => token.type, "value" => value(token.type, nft)},
      TokenView.prepare_token_instance(nft, token)
    )
  end

  defp prepare_nft_collection(collection) do
    %{
      "token" => TokenView.render("token.json", token: collection.token),
      "amount" => string_or_null(collection.distinct_token_instances_count || collection.value),
      "token_instances" =>
        Enum.map(collection.preloaded_token_instances, fn instance ->
          prepare_nft_for_collection(collection.token.type, instance)
        end)
    }
  end

  defp prepare_nft_for_collection(token_type, instance) do
    Map.merge(
      %{"token_type" => token_type, "value" => value(token_type, instance)},
      TokenView.prepare_token_instance(instance, nil)
    )
  end

  defp value("ERC-721", _), do: "1"
  defp value(_, nft), do: nft.current_token_balance && to_string(nft.current_token_balance.value)

  defp string_or_null(nil), do: nil
  defp string_or_null(other), do: to_string(other)

  # TODO think about this approach mb refactor or mark deprecated for example.
  # Suggested solution: batch preload
  @spec fetch_and_render_token_instance(
          Decimal.t(),
          Ecto.Schema.belongs_to(Chain.Token.t()) | nil,
          Chain.Hash.Address.t(),
          Chain.Address.TokenBalance.t()
        ) :: map()
  def fetch_and_render_token_instance(token_id, token, address_hash, token_balance) do
    token_instance =
      case Instance.nft_instance_by_token_id_and_token_address(
             token_id,
             token.contract_address_hash,
             @api_true
           ) do
        # `%{hash: address_hash}` will match with `address_with_info(_, address_hash)` clause in `BlockScoutWeb.API.V2.Helper`
        {:ok, %Instance{} = token_instance} ->
          %Instance{
            token_instance
            | owner: %{hash: address_hash},
              owner_address_hash: address_hash,
              current_token_balance: token_balance
          }

        {:error, :not_found} ->
          %Instance{
            token_id: token_id,
            metadata: nil,
            owner: %Address{hash: address_hash},
            owner_address_hash: address_hash,
            current_token_balance: token_balance,
            token_contract_address_hash: token.contract_address_hash
          }
          |> Instance.put_is_unique(token, @api_true)
      end

    TokenView.render("token_instance.json", %{
      token_instance: token_instance,
      token: token
    })
  end

  @spec creation_status(Address.t()) :: :success | :failed | :selfdestructed | nil
  defp creation_status(address) do
    with true <- Address.smart_contract?(address),
         {status, _bytecode} <- AddressContractView.contract_creation_code(address) do
      case status do
        :ok -> :success
        :failed -> :failed
        :selfdestructed -> :selfdestructed
      end
    else
      _ -> nil
    end
  end

  @spec chain_type_fields(
          map(),
          %{address: Address.t(), creation_transaction_from_address: Address.t()}
        ) :: map()
  case @chain_identity do
    {:filecoin, nil} ->
      defp chain_type_fields(result, %{creation_transaction_from_address: creation_transaction_from_address}) do
        # credo:disable-for-next-line Credo.Check.Design.AliasUsage
        BlockScoutWeb.API.V2.FilecoinView.put_filecoin_robust_address(result, %{
          address: creation_transaction_from_address,
          field_prefix: "creator"
        })
      end

    {:optimism, :celo} ->
      defp chain_type_fields(result, %{address: address}) do
        # credo:disable-for-next-line Credo.Check.Design.AliasUsage
        BlockScoutWeb.API.V2.CeloView.extend_address_json_response(result, address)
      end

    {:zilliqa, nil} ->
      defp chain_type_fields(result, %{address: address}) do
        # credo:disable-for-next-line Credo.Check.Design.AliasUsage
        BlockScoutWeb.API.V2.ZilliqaView.extend_address_json_response(result, address)
      end

    _ ->
      defp chain_type_fields(result, _params) do
        result
      end
  end
end
