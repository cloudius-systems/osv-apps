# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Runs one Elixir application's own test suite (lib/<app>/test, as `make
# test_<app>` does) so that the run can be resumed after the system stops.
#
#   elixir -r osv_ex_run.exs -- APP ELIXIR_SRC STATE_DIR CONSOLE [PORT_TESTS]
#
# PORT_TESTS, if given, is a file of "Module<TAB>test name<TAB>file" lines:
# the tests that start a port program (os:cmd/1, System.cmd/3, Port.open/2),
# found by tracing erlang:open_port/2 over a Linux run of the same suite.
# They are excluded with the reason "spawns a port program", and reported as
# such, so that the guest's run is not cut short by them (see README.md).
#
# It loads the application's test_helper.exs (which calls ExUnit.start with
# the project's own options), adds OsvEx.Formatter, and then requires the test
# files.  The formatter writes one "OSVEX ..." line per event to CONSOLE and
# appends a synced record of each test start and end to STATE_DIR/APP.state.
# Tests run one at a time (max_cases 1) so that a stop is charged to the
# right test.  On start, a test whose start was the last record of an earlier
# boot (it stopped the system) is excluded by name (ExUnit's :test filter); a
# module that stopped it between its tests is excluded by name (:module); and
# test files whose modules all finished in an earlier boot are not loaded
# again.

defmodule OsvEx.State do
  @moduledoc false

  # State lines are tab-separated: test names contain blanks.
  # Reads the state file, records the test (if any) that was running when the
  # last boot stopped, starts a new boot record, and returns
  # {finished_files, stopped_tests, boot, newly_stopped}.
  def load(path) do
    lines =
      case File.read(path) do
        {:ok, b} -> String.split(b, "\n", trim: true)
        {:error, :enoent} -> []
      end

    recs = Enum.map(lines, &String.split(&1, "\t"))
    done = for ["M", file] <- recs, into: MapSet.new(), do: file

    stopped0 = for ["C", m, n] <- recs, into: MapSet.new(), do: {m, n}
    whole0 = for ["X", m] <- recs, into: MapSet.new(), do: m

    # The last record says what was running: a test ("T"), or a module that
    # had started ("S", its setup_all) or had finished some tests ("E") but
    # not all of them.
    new =
      case List.last(recs) do
        ["T", m, n] -> [{:test, m, n}]
        ["S", m] -> [{:module, m}]
        ["E", m, _] -> if MapSet.member?(done_modules(recs), m), do: [], else: [{:module, m}]
        _ -> []
      end

    boot = Enum.count(recs, &match?(["B" | _], &1)) + 1

    lines =
      Enum.map(new, fn
        {:test, m, n} -> ["C\t", m, "\t", n, "\n"]
        {:module, m} -> ["X\t", m, "\n"]
      end)

    File.write!(path, lines ++ ["B\t", Integer.to_string(boot), "\n"], [:append])
    stopped = MapSet.union(stopped0, MapSet.new(for {:test, m, n} <- new, do: {m, n}))
    whole = MapSet.union(whole0, MapSet.new(for {:module, m} <- new, do: m))
    {done, stopped, whole, boot, new}
  end

  defp done_modules(recs), do: for(["D", m] <- recs, into: MapSet.new(), do: m)
end

defmodule OsvEx.Formatter do
  @moduledoc false
  use GenServer

  # Only the first instance reports: ExUnit's own tests start inner ExUnit
  # runs, which start formatters of their own, and their events are not the
  # application's results.
  #
  # ExUnit tells formatters about a test with a cast, just before it spawns
  # the test, so a test that stops the system at once can do so before its
  # start is written.  To keep that window small the formatter runs at the
  # highest priority and writes with raw files (no file server in between),
  # the console line first, then the synced state record.  When a stop still
  # comes first, the runner charges the module instead (see OsvEx.State).
  def init(opts) do
    try do
      Process.register(self(), __MODULE__)
      Process.flag(:priority, :max)
      {:ok, con} = :file.open(System.fetch_env!("OSV_EX_CONSOLE"), [:append, :raw, :binary])
      {:ok, st} = :file.open(System.fetch_env!("OSV_EX_STATE"), [:append, :raw, :binary])
      {:ok, %{con: con, st: st, opts: opts, counts: %{}}}
    rescue
      ArgumentError -> {:ok, :inner}
    end
  end

  def handle_cast(_, :inner), do: {:noreply, :inner}

  def handle_cast({:test_started, %ExUnit.Test{} = t}, s) do
    say(s, ["TC_START ", mod(t), " ", name(t)])
    rec(s, ["T\t", mod(t), "\t", Atom.to_string(t.name)])
    {:noreply, s}
  end

  def handle_cast({:test_finished, %ExUnit.Test{} = t}, s) do
    {outcome, why} = outcome(t.state)
    say(s, ["TC_END ", mod(t), " ", name(t), " ", outcome, " ", why])
    rec(s, ["E\t", mod(t), "\t", Atom.to_string(t.name)])
    {:noreply, %{s | counts: Map.update(s.counts, outcome, 1, &(&1 + 1))}}
  end

  def handle_cast({:module_started, %ExUnit.TestModule{name: m}}, s) do
    say(s, ["MODULE_START ", inspect(m)])
    rec(s, ["S\t", inspect(m)])
    {:noreply, s}
  end

  def handle_cast({:module_finished, %ExUnit.TestModule{name: m, file: file}}, s) do
    rec(s, ["D\t", inspect(m)])
    rec(s, ["M\t", to_string(file)])
    {:noreply, s}
  end

  def handle_cast({:suite_finished, _}, s) do
    say(s, ["SUITE_DONE ", inspect(s.counts)])
    {:noreply, s}
  end

  def handle_cast(_, s), do: {:noreply, s}

  defp outcome(nil), do: {"pass", ""}
  defp outcome({:excluded, r}), do: {"excluded", one_line(r)}
  defp outcome({:skipped, r}), do: {"skipped", one_line(r)}
  defp outcome({:invalid, _}), do: {"invalid", ""}
  defp outcome({:failed, f}), do: {"fail", one_line(inspect(f, limit: 8))}

  defp mod(t), do: inspect(t.module)
  # The console line keeps one field per word, so blanks in names become "_".
  defp name(t), do: t.name |> Atom.to_string() |> String.replace(~r/\s+/, "_")
  defp one_line(x), do: x |> to_string() |> String.replace(~r/\s+/, " ") |> String.slice(0, 300)
  defp say(s, iodata), do: :ok = :file.write(s.con, ["OSVEX ", iodata, "\n"])

  defp rec(s, iodata) do
    :ok = :file.write(s.st, [iodata, "\n"])
    :ok = :file.datasync(s.st)
  end
end

{app, src, state_dir, console, port_tests} =
  case System.argv() do
    [a, s, d, c] -> {a, s, d, c, nil}
    [a, s, d, c, p] -> {a, s, d, c, p}
  end
state = Path.join(state_dir, app <> ".state")
File.mkdir_p!(state_dir)
System.put_env("OSV_EX_CONSOLE", console)
System.put_env("OSV_EX_STATE", state)
{done, stopped, whole, boot, new} = OsvEx.State.load(state)
con = File.open!(console, [:append, :binary])
IO.binwrite(con, "OSVEX APP_START #{app} boot #{boot} elixir #{System.version()} otp #{System.otp_release()}\n")

for r <- new do
  case r do
    {:test, m, n} -> IO.binwrite(con, "OSVEX RESUME_RECORD test #{m} #{n}\n")
    {:module, m} -> IO.binwrite(con, "OSVEX RESUME_RECORD module #{m}\n")
  end
end

# The application's test directory, as the Makefile's test_<app> target uses it.
app_dir = Path.join([src, "lib", app])
{helper, pattern} =
  case app do
    "elixir" -> {"test/elixir/test_helper.exs", "test/elixir/**/*_test.exs"}
    _ -> {"test/test_helper.exs", "test/**/*_test.exs"}
  end

File.cd!(app_dir)
Code.require_file(helper)
config = ExUnit.configuration()

# What not to run, by {module, test name}: the tests that stopped the system
# in an earlier boot and, if given, the tests that start port programs.  A
# module that stopped the system between its tests is skipped whole.  ExUnit's
# :test filter matches names only (several modules have a "test basic"), so
# the runner gives ExUnit the exact list of tests to run instead
# (:only_test_ids), computed once the files are loaded.
port_names =
  if port_tests do
    for line <- File.read!(port_tests) |> String.split("\n", trim: true),
        [m, n | _] = String.split(line, "\t"),
        do: {m, n}
  else
    []
  end

for {m, n} <- port_names, do: IO.binwrite(con, "OSVEX PORT_TEST #{m} #{String.replace(n, " ", "_")}\n")
skip = MapSet.union(stopped, MapSet.new(port_names))

# The CLI formatter stays (ExUnit's own tests expect it), but its progress
# dots go to STATE_DIR/APP.out, not the console, where they would mix with
# the system's own messages when it stops.
{:ok, out} = File.open(Path.join(state_dir, app <> ".out"), [:append, :utf8])
Process.group_leader(self(), out)

ExUnit.configure(
  formatters: [ExUnit.CLIFormatter, OsvEx.Formatter],
  exclude: Keyword.get(config, :exclude, []) ++ for(m <- whole, do: {:module, m}),
  max_cases: 1
)

files = Path.wildcard(pattern) |> Enum.reject(&MapSet.member?(done, Path.expand(&1)))
IO.binwrite(con, "OSVEX APP_PLAN #{app} files #{length(files)} done #{MapSet.size(done)} " <>
  "stopped_tests #{MapSet.size(stopped)} stopped_modules #{Enum.join(whole, ",")}\n")
# Load the files one by one, so that one that does not compile is reported
# and does not keep the others from running.
for file <- files do
  case Kernel.ParallelCompiler.require([file], return_diagnostics: true) do
    {:ok, _, _} -> :ok
    {:error, errors, _} -> IO.binwrite(con, "OSVEX LOAD_FAIL #{file} #{length(errors)}\n")
  end
end

# Every test of every loaded module, minus the ones to skip (one at a time,
# max_cases 1, so the test running when the system stops is known).  Only
# when there is something to skip: ExUnit's own tests start inner runs that
# would inherit the list and find none of their tests in it.
if MapSet.size(skip) > 0 do
  modules = for {m, _} <- :code.all_loaded(), function_exported?(m, :__ex_unit__, 0), do: m
  ids =
    for m <- modules, t <- m.__ex_unit__().tests,
        not MapSet.member?(skip, {inspect(m), Atom.to_string(t.name)}),
        do: {m, t.name}

  IO.binwrite(con, "OSVEX APP_IDS #{app} modules #{length(modules)} tests #{length(ids)}\n")
  ExUnit.configure(only_test_ids: MapSet.new(ids))
end

result = ExUnit.run()
IO.binwrite(con, "OSVEX APP_DONE #{app} #{inspect(result)}\n")
File.close(con)
System.halt(0)
