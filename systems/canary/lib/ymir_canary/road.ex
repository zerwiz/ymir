defmodule YmirCanary.Road do
  @moduledoc """
  The dummy errand, driven down the real roads. Each step takes the run so far and answers
  {:ok, detail, run} or {:error, reason}. Steps that wait are bounded by the cycle's deadline.
  """
  alias YmirCanary.Shell

  def dispatch(cfg, run) do
    args = [
      cfg.eindri_start,
      task(cfg, run),
      "--id", run.id,
      "--project", cfg.project,
      "--kind", cfg.kind,
      "--sender", "arm #{cfg.machine} · canary · #{cfg.machine}"
    ]

    # no claim: a claim is a commit in the home, and an hourly one is noise
    opts = [
      cd: cfg.project,
      env: [{"YMIR_CLAIMS", "off"} | house_env(cfg)],
      timeout_s: max(div(cfg.dispatch_timeout_ms, 1000), 1)
    ]

    case Shell.run("bash", args, opts) do
      {:ok, out} ->
        case meta(cfg, run.id) do
          %{"worktree" => tree} -> {:ok, "an Eindri is seated", Map.put(run, :worktree, tree)}
          _ -> {:error, "eindri-start said yes but recorded no worktree: #{Shell.tail(out)}"}
        end

      {:error, reason} ->
        {:error, "eindri-start could not seat the worker (#{reason})"}
    end
  end

  def work(cfg, run) do
    file = Path.join(run.worktree, ".canary-work/beat.txt")

    wait(cfg, fn ->
      cond do
        contains?(file, run.nonce) -> {:ok, "the Eindri wrote its file", run}
        ended = ended_badly(cfg, run.id) -> {:error, "the Eindri ended without working: #{ended}"}
        true -> :wait
      end
    end)
  end

  def report(cfg, run) do
    file = Path.join(run.worktree, ".canary-work/reply.out")

    wait(cfg, fn ->
      case File.read(file) do
        {:ok, text} ->
          cond do
            String.contains?(text, ~s("yes")) -> {:ok, "reply.sh delivered the report", run}
            String.contains?(text, ~s("no")) -> {:error, "reply.sh could not deliver: #{Shell.tail(text)}"}
            true -> :wait
          end

        _ ->
          :wait
      end
    end)
  end

  @doc "The report counts only when it is in the helm's queue (or its drain ledger, if already read)."
  def wake(cfg, run) do
    needle = "canary-report #{run.nonce}"
    files = Enum.map([".wake-queue", "wake-ledger.log"], &Path.join(cfg.state, &1))

    wait(cfg, fn ->
      if Enum.any?(files, &contains?(&1, needle)),
        do: {:ok, "the report reached the helm's wake queue", run},
        else: :wait
    end)
  end

  @doc """
  A pull request onto the throwaway base. It is built without touching any checkout: one new beat file,
  and the previous run's file removed (that is the revert).
  """
  def pr(cfg, run) do
    branch = "canary/beat-#{cfg.seat_key}-#{run.stamp}"
    dir = ".canary/#{cfg.seat_key}"
    note = "docs/fixes/canary/beat-#{cfg.seat_key}"
    index = Path.join(System.tmp_dir!(), "#{run.id}.index")
    beat = Path.join(run.worktree, ".canary-work/beat.txt")

    env = [
      {"GIT_INDEX_FILE", index},
      {"GIT_AUTHOR_NAME", "Ymir canary"},
      {"GIT_AUTHOR_EMAIL", "canary@ymir.invalid"},
      {"GIT_COMMITTER_NAME", "Ymir canary"},
      {"GIT_COMMITTER_EMAIL", "canary@ymir.invalid"}
    ]

    git = fn args ->
      case Shell.run(cfg.git, ["-C", cfg.project | args], env: env) do
        {:ok, out} -> String.trim(out)
        {:error, reason} -> throw({:git, hd(args), reason})
      end
    end

    try do
      ensure_base(cfg, git)
      git.(["fetch", "--quiet", "origin", cfg.base])
      parent = git.(["rev-parse", "FETCH_HEAD"])
      git.(["read-tree", parent])

      listed = git.(["ls-tree", "-r", "--name-only", parent, "--", dir, "docs/fixes/canary"])

      for old <- String.split(listed, "\n", trim: true),
          String.starts_with?(old, dir <> "/") or String.starts_with?(old, note),
          do: git.(["update-index", "--force-remove", old])

      add = fn source, path ->
        blob = git.(["hash-object", "-w", source])
        git.(["update-index", "--add", "--cacheinfo", "100644,#{blob},#{path}"])
      end

      add.(beat, "#{dir}/#{run.stamp}.txt")
      # the judge refuses a change with no record, so the beat carries its own, as any change does
      note_file = Path.join(run.worktree, ".canary-work/note.md")
      File.write!(note_file, fix_note(cfg, run, dir))
      add.(note_file, "#{note}-#{run.stamp}.md")
      tree = git.(["write-tree"])
      commit = git.(["commit-tree", tree, "-p", parent, "-m", "canary: beat #{run.stamp}"])
      git.(["push", "--quiet", "origin", "#{commit}:refs/heads/#{branch}"])
      open_pr(cfg, run, branch)
    catch
      {:git, what, reason} -> {:error, "git #{what} failed (#{reason})"}
    after
      File.rm(index)
    end
  end

  defp fix_note(cfg, run, dir) do
    """
    ## canary · #{run.stamp} — the hourly beat

    ### Why

    The end-to-end canary (plan 392) sends one small change down the real delivery road, so a broken
    review or merge is seen within the hour. It lands on `#{cfg.base}`, never on main.

    ### Files

    - `#{dir}/#{run.stamp}.txt` (the previous run's beat and note are removed)
    """
  end

  # the throwaway base is cut from main the first time any seat needs it
  defp ensure_base(cfg, git) do
    case Shell.run(cfg.git, ["-C", cfg.project, "ls-remote", "--exit-code", "--heads", "origin", cfg.base]) do
      {:ok, _} ->
        :ok

      {:error, "exit 2:" <> _} ->
        git.(["fetch", "--quiet", "origin", "main"])
        git.(["push", "--quiet", "origin", "FETCH_HEAD:refs/heads/#{cfg.base}"])

      {:error, reason} ->
        throw({:git, "ls-remote", reason})
    end
  end

  defp open_pr(cfg, run, branch) do
    body = """
    The hourly end-to-end canary (plan 392). It targets the throwaway branch `#{cfg.base}`, never main.
    The request, in full: add one beat file under `.canary/` and its fix note under `docs/fixes/canary/`,
    and remove the previous run's two files. Nothing else changes.
    Judge it like any pull request: its review and merge are two of the links being proven.
    """

    args = ["pr", "create", "-R", cfg.repo, "--base", cfg.base, "--head", branch,
            "--title", "canary: beat #{run.stamp}", "--body", body]

    case Shell.run(cfg.gh, args) do
      {:ok, out} ->
        case Regex.run(~r{/pull/(\d+)}, out) do
          [_, number] ->
            {:ok, "pull request ##{number} is open", Map.put(run, :pr, number)}

          nil ->
            {:error, "gh pr create printed no pull request address"}
        end

      {:error, reason} ->
        {:error, "gh pr create failed (#{reason})"}
    end
  end

  @doc """
  Passes when the judge approved the pull request's CURRENT head. A rework verdict does not end the wait:
  the heart mends the pull request and judges the new head. Only the PR author's comments count (a
  stranger's copy of the judge's words does not). At the deadline it says what it last saw.
  """
  def review(cfg, run) do
    review(cfg, run, System.monotonic_time(:millisecond) + cfg.review_timeout_ms, "nothing yet")
  end

  defp review(cfg, run, deadline, seen) do
    case judged(cfg, run) do
      {:wait, now_seen} ->
        if System.monotonic_time(:millisecond) >= deadline do
          {:error, "no approval of pull request ##{run.pr} in #{div(cfg.review_timeout_ms, 1000)}s; last seen: #{now_seen || seen}"}
        else
          Process.sleep(cfg.poll_ms)
          review(cfg, run, deadline, now_seen || seen)
        end

      answer ->
        answer
    end
  end

  defp judged(cfg, run) do
    case view(cfg, run.pr) do
      {:ok, %{"state" => "MERGED"}} ->
        {:ok, "reviewed and merged", run}

      {:ok, %{"state" => "CLOSED"}} ->
        {:error, "pull request ##{run.pr} was closed without a merge"}

      {:ok, %{"author" => %{"login" => me}, "comments" => comments, "headRefOid" => oid}} ->
        said = for %{"author" => %{"login" => ^me}, "body" => body} <- comments, do: body
        head = String.slice(oid, 0, 12)

        cond do
          Enum.any?(said, &String.starts_with?(&1, "The judge approved head `#{head}`")) ->
            {:ok, "the heart approved pull request ##{run.pr}", run}

          Enum.any?(said, &String.starts_with?(&1, "The judge asks for rework on head `#{head}`")) ->
            {:wait, "the judge asked for rework on head #{head}"}

          Enum.any?(said, &String.starts_with?(&1, "The judge asks for rework")) ->
            {:wait, "rework was asked, and the new head #{head} is not judged yet"}

          true ->
            {:wait, "no verdict from the judge on head #{head}"}
        end

      {:error, reason} ->
        {:wait, "the pull request could not be read (#{inspect(reason) |> String.slice(0, 200)})"}

      _ ->
        {:wait, "gh answered without the fields the check needs"}
    end
  end

  def merge(cfg, run) do
    wait(cfg, fn ->
      case view(cfg, run.pr) do
        {:ok, %{"state" => "MERGED"}} -> {:ok, "pull request ##{run.pr} is merged", Map.put(run, :merged, true)}
        {:ok, %{"state" => "CLOSED"}} -> {:error, "pull request ##{run.pr} was closed without a merge"}
        _ -> :wait
      end
    end)
  end

  defp view(cfg, number) do
    case Shell.run(cfg.gh, ["pr", "view", number, "-R", cfg.repo, "--json", "state,author,comments,headRefOid"]) do
      {:ok, out} -> JSON.decode(out)
      error -> error
    end
  end

  @doc "Close what the run opened: the worker's pane, and a pull request that never merged."
  def cleanup(cfg, run) do
    if run[:pr] && !run[:merged] do
      Shell.run(cfg.gh, ["pr", "close", run.pr, "-R", cfg.repo, "--delete-branch",
                         "--comment", "The canary gave up on this run."])
    end

    if run[:worktree], do: close_worker(cfg, run)
    :ok
  end

  # The pane is closed; nothing is deleted. The worktree and the errand's records stay for the
  # house's own reaper (bin/forge/worktree-reap.py): a checker does not remove files.
  defp close_worker(cfg, run) do
    # said first, so the liveness sweep does not report the closed pane as a dead worker
    File.write(Path.join(cfg.state, "#{run.id}.status"), "done: closed by the canary\n", [:append])

    with {:error, reason} <- Shell.run("bash", [cfg.engine, "stop", run.id], env: house_env(cfg)) do
      IO.puts(:stderr, "canary: could not close the worker #{run.id}: #{reason}")
    end
  end

  # a canary started from inside a seat must not hand that seat's private shelf to the engine
  defp house_env(cfg) do
    [
      {"BROKK_STATE_OVERRIDE", cfg.state},
      {"BROKK_MACHINE_STATE_DIR", nil},
      {"YMIR_ERRAND_ID", nil},
      {"YMIR_SMITH", nil}
    ]
  end

  defp task(cfg, run) do
    """
    # Task

    CANARY #{run.nonce}: an automatic health check of the fleet's road. Do exactly these steps and nothing
    else. Do not read plans, do not commit, push, open a pull request or run the terminal act.

    1. In your worktree, write the file:
       mkdir -p .canary-work && printf '%s\\n' '#{run.nonce}' > .canary-work/beat.txt
    2. Send the report and keep what the door says:
       bash #{cfg.reply} --errand #{run.id} 'canary-report #{run.nonce}' > .canary-work/reply.out 2>&1
    3. Stop.
    """
  end

  def meta(cfg, id) do
    case File.read(Path.join(cfg.state, "#{id}.meta")) do
      {:ok, text} ->
        for line <- String.split(text, "\n"), [k, v] <- [String.split(line, "=", parts: 2)], into: %{}, do: {k, v}

      _ ->
        %{}
    end
  end

  defp ended_badly(cfg, id) do
    with {:ok, text} <- File.read(Path.join(cfg.state, "#{id}.status")),
         last when is_binary(last) <- text |> String.split("\n", trim: true) |> List.last(),
         true <- Regex.match?(~r/^(failed|dead|blocked|stopped)\b/i, last) do
      last
    else
      _ -> nil
    end
  end

  defp contains?(path, needle) do
    case File.read(path) do
      {:ok, text} -> String.contains?(text, needle)
      _ -> false
    end
  end

  defp wait(cfg, check) do
    case check.() do
      :wait ->
        Process.sleep(cfg.poll_ms)
        wait(cfg, check)

      answer ->
        answer
    end
  end
end
