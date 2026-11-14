defmodule Ecto.Adapters.SQLite3.DriverTest do
  use ExUnit.Case, async: true

  import Ecto.Query

  alias Ecto.Adapters.SQLite3
  alias Ecto.Adapters.SQLite3.Connection
  alias EctoSQLite3.TestDriver

  defmodule Repo do
    use Ecto.Repo, otp_app: :ecto_sqlite3, adapter: Ecto.Adapters.SQLite3
  end

  defmodule Note do
    use Ecto.Schema

    schema "notes" do
      field(:title, :string)
    end

    def changeset(note, attrs) do
      note
      |> Ecto.Changeset.cast(attrs, [:title])
      |> Ecto.Changeset.unique_constraint(:title)
    end
  end

  setup do
    database = Temp.path!()
    on_exit(fn -> File.rm(database) end)
    config = [database: database, driver: TestDriver, pool_size: 1, log: false]
    start_supervised!({Repo, config})
    Repo.query!("CREATE TABLE notes (id INTEGER PRIMARY KEY, title TEXT UNIQUE)")
    :ok
  end

  test "application startup and storage operations use the configured driver" do
    database = Temp.path!()
    on_exit(fn -> File.rm(database) end)
    config = [database: database, driver: TestDriver]

    assert {:ok, _} = SQLite3.ensure_all_started(config, :temporary)
    assert_received {:test_driver, :otp_app}
    assert :ok = SQLite3.storage_up(config)
    assert_received {:test_driver, :storage_up}
    assert :up = SQLite3.storage_status(config)
    assert_received {:test_driver, :storage_status}
    assert :ok = SQLite3.storage_down(config)
    assert_received {:test_driver, :storage_down}
    refute File.exists?(database)
  end

  defmodule StorageDriver do
    def otp_app, do: :ecto_sqlite3_storage_test

    def storage_up(_config), do: if(started?(), do: :ok, else: {:error, :app_stopped})
    def storage_down(_config), do: storage_up([])

    def storage_status(_config),
      do: if(started?(), do: :up, else: {:error, :app_stopped})

    defp started?, do: List.keymember?(Application.started_applications(), otp_app(), 0)
  end

  test "storage callbacks start the custom driver's application" do
    app = StorageDriver.otp_app()
    :ok = :application.load({:application, app, applications: [:kernel, :stdlib]})

    on_exit(fn ->
      Application.stop(app)
      Application.unload(app)
    end)

    config = [driver: StorageDriver]

    assert :ok = SQLite3.storage_up(config)
    assert :ok = Application.stop(app)
    assert :up = SQLite3.storage_status(config)
    assert :ok = Application.stop(app)
    assert :ok = SQLite3.storage_down(config)
  end

  test "a directly supervised connection uses Exqlite defaults" do
    dir = Temp.mkdir!()
    on_exit(fn -> File.rm_rf(dir) end)
    pool = start_supervised!({Connection, database: Path.join(dir, "direct.db")})

    assert {:ok, %{rows: [[-64_000]]}} =
             Connection.query(pool, "PRAGMA cache_size", [], [])

    assert {:ok, %{rows: [[2]]}} = Connection.query(pool, "PRAGMA temp_store", [], [])
  end

  test "custom connections receive only explicitly configured SQLite options" do
    assert %{rows: [[0]]} = Repo.query!("PRAGMA temp_store")
  end

  test "repeated queries use the driver's prepared query" do
    assert Repo.all(Note) == []
    assert_received {:test_driver, :prepare, "SELECT " <> _}

    assert Repo.all(Note) == []
    assert_received {:test_driver, :prepared?, true}
    refute_received {:test_driver, :prepare, "SELECT " <> _}
  end

  test "queries run through the driver, whose results and errors are read by their shape" do
    assert %TestDriver.Result{} = Repo.query!("SELECT 1")

    note = Repo.insert!(%Note{title: "a"})
    assert [%Note{title: "a"}] = Repo.all(Note)
    Repo.update!(Ecto.Changeset.change(note, title: "b"))
    assert ["b"] = Repo.all(from(n in Note, select: n.title))

    assert [%Note{title: "b"}] =
             Note
             |> Repo.stream()
             |> then(&Repo.transact(fn -> {:ok, Enum.to_list(&1)} end))
             |> elem(1)

    assert {:error, changeset} = Repo.insert(Note.changeset(%Note{}, %{title: "b"}))
    assert {"has already been taken", _} = changeset.errors[:title]

    assert {:error, %TestDriver.Error{message: "no such table: missing"}} =
             Repo.query("SELECT * FROM missing")

    %{pid: pool, opts: opts} = Ecto.Adapter.lookup_meta(Repo)

    assert {:error, %TestDriver.Error{}} =
             Connection.prepare_execute(
               pool,
               "q",
               "SELECT * FROM missing",
               [],
               opts
             )

    assert Repo.explain(:all, Note) =~ "SCAN"
    Repo.delete!(note)
    assert Repo.all(Note) == []
  end

  test "per-query options preserve the repo driver" do
    assert %TestDriver.Result{rows: [[1]]} =
             Repo.query!("SELECT 1", [], driver: SQLite3.Driver.Exqlite)
  end

  test "transactions go through the driver's callbacks" do
    assert {:error, :undone} =
             Repo.transaction(fn ->
               assert Repo.in_transaction?()
               Repo.insert!(%Note{title: "a"})
               Repo.rollback(:undone)
             end)

    assert_received {:test_driver, :transaction, _opts}
    assert_received {:test_driver, :in_transaction?}
    assert_received {:test_driver, :rollback, :undone}
    assert Repo.all(Note) == []
  end
end
