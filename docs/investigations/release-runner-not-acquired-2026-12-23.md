# Release run dropped before it started (December 23, 2026)

## Symptom

The Release workflow for the `v0.17.0-beta.1` tag (pushed 12:41 UTC) ended 15 minutes later as failed, with its only job `cancelled`. The job had no steps, no runner name and no downloadable log (the log request returns `BlobNotFound`). The Homebrew workflow that follows Release was skipped.

## Evidence

- Job annotation (`gh api repos/<owner>/<repo>/check-runs/<job id>/annotations`): "The job was not acquired by Runner of type hosted even after multiple attempts".
- Both CI and Release use `runs-on: xcode-27`, the public GitHub-hosted label for the `xcode-27-arm64` image (macOS 27.0.1, Xcode 27.2). The label is unchanged since the image's general availability, and earlier releases (0.16.5 to 0.16.11) ran on it.
- CI for the same commit started at 12:42 and passed, so the label itself works. Earlier releases also ran at the same time as CI, so the two runs do not block each other.
- A later CI run (16:18) waited about 5.5 minutes in the queue before it got a runner.
- githubstatus.com listed no Actions incident at the time.
- Since its publication on December 23, Nokcanlaunch's CI, Release, engine-watch and Wine Mac driver workflows also use `xcode-27` under the same account. Each Nokcanlaunch CI run holds a runner for its Wine regressions (up to 60 minutes).
- A manual re-run at 16:24 was dropped the same way at 16:39. During that time a Nokcanlaunch CI job (from 16:22) and a Nokcandu CI job (16:24 to 16:33) held `xcode-27` runners. A second re-run at 16:40, with only the Nokcanlaunch job running, got a runner within 30 seconds.
- Both times, a CI job queued after the release started first. Queued jobs are not started strictly in order.

## Conclusion

The job was dropped because no `xcode-27` runner became free for it before GitHub stopped trying. The account's other `xcode-27` jobs, now including Nokcandu's and Nokcanlaunch's CI, compete for the same runners. The exact concurrency limit is not documented and was not measured. The workflow and the build were not at fault. Re-running the run (`gh run rerun <run id>`) queues it again.

Not verified: the account's Actions billing could not be read with the available token (it needs the `user` scope), so a spending limit was not ruled out directly. Because other runs that day did start, queue capacity is the more likely cause.

## Change

`.github/workflows/runner-retry.yml` runs after every CI or Release run that fails or is cancelled. It reads the annotations of the failed jobs and re-runs them (`gh run rerun --failed`) only when every one of them failed this way, up to attempt 3. A run that failed in its steps is left alone. The check was tested against this run (matches) and the CI failure of 07:32 the same day, a real test failure (does not match).

## Alternatives considered

- `macos-26` / `macos-latest`: these images ship Xcode up to 26.6, and `scripts/check-xcode-toolchain.sh` requires Xcode 27.2 (27B52), so they cannot stand in.
- A longer queue wait cannot be configured: `timeout-minutes` only limits a job once it has started.

## Follow-up: Homebrew run dropped (December 24, 2026)

The `v0.17.2` Release run was itself dropped on its first attempt; `Runner retry` re-ran it automatically and attempt 2 succeeded. That re-run then started the Homebrew workflow as usual, but the Homebrew run (`runs-on: macos-15`) was cancelled after 15 minutes with no step run and the same annotation, "The job was not acquired by Runner of type hosted even after multiple attempts", plus "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times". So the drop is not limited to the `xcode-27` label. `Runner retry` only followed CI and Release, so nothing re-queued it and the tap stayed at 0.17.1. The run was re-run by hand, and `Homebrew` is now in `Runner retry`'s `workflows` list in Nokcandu and Nokcanlaunch. Re-running a Homebrew run keeps its original `workflow_run` event, so it still tests and publishes the tag of the release that triggered it. Verified: the automatic retry of a dropped Release run, Homebrew following a Release re-run started by `Runner retry`, and the annotation on the dropped Homebrew job. Not verified: an automatic retry of a dropped Homebrew run, which needs another drop to happen. Because a retried Homebrew run can now finish up to about 45 minutes late, its "Write the cask to the tap" step skips the write after a release when that release is no longer the latest, so a late run cannot put an older cask over a newer one (manual runs with publishing ticked still write).

## Undo

Delete `.github/workflows/runner-retry.yml`, or remove `Homebrew` from its `workflows` list to stop retrying only the cask test.
