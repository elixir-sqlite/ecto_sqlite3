defmodule EctoSQLite3.TestDriver.Query do
  @moduledoc false
  defstruct [:name, :statement, :prepared]

  defimpl DBConnection.Query do
    def parse(query, _opts), do: query
    def describe(query, _opts), do: query
    def encode(%{prepared: %Exqlite.Query{}}, params, _opts), do: params
    def decode(_query, result, _opts), do: result
  end

  defimpl String.Chars do
    def to_string(query), do: IO.iodata_to_binary(query.statement)
  end
end

defmodule EctoSQLite3.TestDriver.Result do
  @moduledoc false
  defstruct [:columns, :rows, :num_rows]
end

defmodule EctoSQLite3.TestDriver.Error do
  @moduledoc false
  defexception [:message]
end

defmodule EctoSQLite3.TestDriver.Connection do
  @moduledoc false
  use DBConnection

  alias EctoSQLite3.TestDriver.{Error, Query, Result}

  @impl true
  def connect(opts), do: Exqlite.Connection.connect(opts)

  @impl true
  def disconnect(err, state), do: Exqlite.Connection.disconnect(err, state)

  @impl true
  def checkout(state), do: Exqlite.Connection.checkout(state)

  @impl true
  def ping(state), do: Exqlite.Connection.ping(state)

  @impl true
  def handle_status(opts, state), do: Exqlite.Connection.handle_status(opts, state)

  @impl true
  def handle_begin(opts, state),
    do: convert(Exqlite.Connection.handle_begin(opts, state))

  @impl true
  def handle_commit(opts, state),
    do: convert(Exqlite.Connection.handle_commit(opts, state))

  @impl true
  def handle_rollback(opts, state),
    do: convert(Exqlite.Connection.handle_rollback(opts, state))

  @impl true
  def handle_prepare(query, opts, state) do
    send(self(), {:test_driver, :prepare, query.statement})

    case Exqlite.Connection.handle_prepare(exqlite(query), opts, state) do
      {:ok, prepared, state} -> {:ok, %{query | prepared: prepared}, state}
      other -> convert(other)
    end
  end

  @impl true
  def handle_execute(query, params, opts, state) do
    case Exqlite.Connection.handle_execute(exqlite(query), params, opts, state) do
      {:ok, prepared, result, state} ->
        {:ok, %{query | prepared: prepared}, result(result), state}

      other ->
        convert(other)
    end
  end

  @impl true
  def handle_close(query, opts, state),
    do: convert(Exqlite.Connection.handle_close(exqlite(query), opts, state))

  @impl true
  def handle_declare(query, params, opts, state) do
    case Exqlite.Connection.handle_declare(exqlite(query), params, opts, state) do
      {:ok, prepared, cursor, state} ->
        {:ok, %{query | prepared: prepared}, cursor, state}

      other ->
        convert(other)
    end
  end

  @impl true
  def handle_fetch(query, cursor, opts, state) do
    case Exqlite.Connection.handle_fetch(exqlite(query), cursor, opts, state) do
      {cont, result, state} when cont in [:cont, :halt] -> {cont, result(result), state}
      other -> convert(other)
    end
  end

  @impl true
  def handle_deallocate(query, cursor, opts, state),
    do:
      convert(Exqlite.Connection.handle_deallocate(exqlite(query), cursor, opts, state))

  defp exqlite(%Query{prepared: nil} = query),
    do: Exqlite.Query.build(name: query.name, statement: query.statement)

  defp exqlite(%Query{prepared: prepared}), do: prepared

  defp convert({:ok, %Exqlite.Result{} = result, state}),
    do: {:ok, result(result), state}

  defp convert({status, %Exqlite.Error{} = err, state}), do: {status, error(err), state}
  defp convert(other), do: other

  defp result(%Exqlite.Result{} = r),
    do: %Result{columns: r.columns, rows: r.rows, num_rows: r.num_rows}

  defp error(%Exqlite.Error{message: message}), do: %Error{message: message}
end

defmodule EctoSQLite3.TestDriver do
  @moduledoc """
  A driver that is not `Ecto.Adapters.SQLite3.Driver.Exqlite`: its own
  connection module, query, result and error structs, over Exqlite's
  connection. Its transaction callbacks send the calling process a message,
  then call the adapter's defaults.
  """

  @behaviour Ecto.Adapters.SQLite3.Driver

  alias Ecto.Adapters.SQLite3.Driver
  alias EctoSQLite3.TestDriver.{Connection, Error, Query}

  @impl true
  def connection_module, do: Connection

  @impl true
  def otp_app do
    send(self(), {:test_driver, :otp_app})
    :exqlite
  end

  @impl true
  def query(name, statement), do: %Query{name: name, statement: statement}

  @impl true
  def prepared?(%Query{prepared: prepared}) do
    send(self(), {:test_driver, :prepared?, prepared != nil})
    prepared != nil
  end

  @impl true
  def storage_up(config) do
    send(self(), {:test_driver, :storage_up})
    Driver.Exqlite.storage_up(config)
  end

  @impl true
  def storage_down(config) do
    send(self(), {:test_driver, :storage_down})
    Driver.Exqlite.storage_down(config)
  end

  @impl true
  def storage_status(config) do
    send(self(), {:test_driver, :storage_status})
    Driver.Exqlite.storage_status(config)
  end

  @impl true
  def transaction(meta, opts, fun, default) do
    send(self(), {:test_driver, :transaction, opts})
    default.(meta, opts, fun)
  end

  @impl true
  def rollback(meta, value, default) do
    send(self(), {:test_driver, :rollback, value})
    default.(meta, value)
  end

  @impl true
  def in_transaction?(meta, default) do
    send(self(), {:test_driver, :in_transaction?})
    default.(meta)
  end
end
