defmodule Ecto.Adapters.SQLite3.Driver do
  @moduledoc """
  What `Ecto.Adapters.SQLite3` needs from a SQLite `DBConnection` driver.

  The repo's `:driver` option selects the driver, and defaults to
  `Ecto.Adapters.SQLite3.Driver.Exqlite`:

      config :my_app, MyApp.Repo,
        adapter: Ecto.Adapters.SQLite3,
        driver: MyApp.SQLiteDriver

  The adapter generates SQLite SQL and converts types for every driver. A
  driver's results are accepted by shape: any struct or map with `:columns`,
  `:rows` and `:num_rows`. Its errors are exceptions with a `:message`, which
  the adapter reads to recognize constraint errors.
  """

  @doc """
  The `DBConnection` module that implements connections.

  The connection releases the statements it prepares: neither the adapter
  nor Ecto SQL calls `DBConnection.close/3`. It releases a stream's
  statement in `handle_deallocate/4`, which also runs when enumeration
  stops early.
  """
  @callback connection_module() :: module

  @doc """
  The driver's OTP application. Start it before starting the repo, typically
  by declaring the driver as a runtime dependency. Ecto's migrator and the
  adapter's storage callbacks start it when they run.
  """
  @callback otp_app() :: atom

  @doc """
  Builds a query struct for `statement`.

  The struct must have a `:statement` field, which the adapter prepares
  again when a cached query is no longer prepared. It must implement
  `String.Chars` to return the statement, which Ecto SQL uses for cached
  queries, for example to stream them.
  """
  @callback query(name :: String.t() | nil, statement :: iodata) ::
              DBConnection.Query.t()

  @doc """
  Whether a cached query is still prepared. The adapter executes a prepared
  query directly and prepares an unprepared one again from its statement.
  """
  @callback prepared?(query :: DBConnection.Query.t()) :: boolean

  @doc "Creates the database, for `mix ecto.create`, as `c:Ecto.Adapter.Storage.storage_up/1` does."
  @callback storage_up(config :: keyword) :: :ok | {:error, term}

  @doc "Drops the database, for `mix ecto.drop`, as `c:Ecto.Adapter.Storage.storage_down/1` does."
  @callback storage_down(config :: keyword) :: :ok | {:error, term}

  @doc "Whether the database exists, as `c:Ecto.Adapter.Storage.storage_status/1` reports it."
  @callback storage_status(config :: keyword) :: :up | :down | {:error, term}

  @doc """
  Runs in place of the adapter's `c:Ecto.Adapter.Transaction.transaction/3`.
  `default` is the adapter's own implementation.
  """
  @callback transaction(
              adapter_meta :: Ecto.Adapter.adapter_meta(),
              opts :: keyword,
              fun :: (-> term),
              default :: (Ecto.Adapter.adapter_meta(), keyword, (-> term) -> term)
            ) :: {:ok, term} | {:error, term}

  @doc """
  Runs in place of the adapter's `c:Ecto.Adapter.Transaction.rollback/2`.
  `default` is the adapter's own implementation.
  """
  @callback rollback(
              adapter_meta :: Ecto.Adapter.adapter_meta(),
              value :: term,
              default :: (Ecto.Adapter.adapter_meta(), term -> no_return)
            ) :: no_return

  @doc """
  Runs in place of the adapter's
  `c:Ecto.Adapter.Transaction.in_transaction?/1`. `default` is the adapter's
  own implementation.
  """
  @callback in_transaction?(
              adapter_meta :: Ecto.Adapter.adapter_meta(),
              default :: (Ecto.Adapter.adapter_meta() -> boolean)
            ) :: boolean

  @optional_callbacks transaction: 4, rollback: 3, in_transaction?: 2

  @doc false
  def from_config(config) do
    config
    |> Keyword.get(:driver, Ecto.Adapters.SQLite3.Driver.Exqlite)
    |> Code.ensure_loaded!()
  end
end
