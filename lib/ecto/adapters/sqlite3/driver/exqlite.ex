defmodule Ecto.Adapters.SQLite3.Driver.Exqlite do
  @moduledoc """
  The default driver: `Exqlite`, on a database file on local disk.
  """

  @behaviour Ecto.Adapters.SQLite3.Driver

  @impl true
  def connection_module, do: Exqlite.Connection

  @impl true
  def otp_app, do: :exqlite

  @impl true
  def query(name, statement),
    do: Exqlite.Query.build(name: name, statement: statement)

  @impl true
  def prepared?(%Exqlite.Query{ref: ref}), do: ref != nil

  @impl true
  def storage_down(options) do
    db_path = Keyword.fetch!(options, :database)

    case File.rm(db_path) do
      :ok ->
        File.rm(db_path <> "-shm")
        File.rm(db_path <> "-wal")
        :ok

      _otherwise ->
        {:error, :already_down}
    end
  end

  @impl true
  def storage_status(options) do
    db_path = Keyword.fetch!(options, :database)

    if File.exists?(db_path) do
      :up
    else
      :down
    end
  end

  @impl true
  def storage_up(options) do
    database = Keyword.get(options, :database)
    pool_size = Keyword.get(options, :pool_size)

    cond do
      is_nil(database) ->
        raise ArgumentError,
              """
              No SQLite database path specified. Please check the configuration for your Repo.
              Your config/*.exs file should have something like this in it:

                config :my_app, MyApp.Repo,
                  adapter: Ecto.Adapters.SQLite3,
                  database: "/path/to/sqlite/database"
              """

      File.exists?(database) ->
        {:error, :already_up}

      database == ":memory:" && pool_size != 1 ->
        raise ArgumentError, """
        In memory databases must have a pool_size of 1
        """

      true ->
        {:ok, state} = Exqlite.Connection.connect(options)
        :ok = Exqlite.Connection.disconnect(:normal, state)
    end
  end
end
