# Homebrew

Nokcandu is installed with Homebrew from its own tap:

```bash
brew install --cask seastwood/tap/nokcandu
```

Installing by the full name trusts this one cask (Homebrew 6 loads nothing from a third-party tap until it's
trusted; see Homebrew's [Tap Trust](https://docs.brew.sh/Tap-Trust)), so no separate `brew trust` is needed.

The cask lives in [seastwood/homebrew-tap](https://github.com/seastwood/homebrew-tap) as `Casks/nokcandu.rb`.
It's made from `nokcandu.rb.in` here by `render-cask.sh` (version and the DMG's SHA-256). After each release
(not pre-releases) the **Homebrew** workflow makes the cask for it and tests it on a clean Mac (GitHub's
macos-15 runner): `brew style`, `brew audit --online --strict`, install, the installed version, installing again,
and `brew uninstall --zap`. Only if all of that passes does it write the cask to the tap, using the
`HOMEBREW_TAP_TOKEN` secret (a fine-grained token with Contents read and write on the tap repository only);
without the secret the tap is left as it is. Run the workflow by hand (Actions → Homebrew → Run workflow) to test
any release, and tick "Write the cask to the tap" to publish it.

## Setting up the tap (once)

1. Create the public repository `seastwood/homebrew-tap` (the `homebrew-` prefix is what lets
   `seastwood/tap` work as a short name).
2. Create a fine-grained personal access token limited to that repository, with Contents: Read and write.
3. Add it to this repository as the Actions secret `HOMEBREW_TAP_TOKEN`.
4. Run Actions → Homebrew → Run workflow with "Write the cask to the tap" ticked: it tests the latest release
   and writes `Casks/nokcandu.rb`. After that, every release does this by itself.

## Checking a cask

```bash
brew style --cask Casks/nokcandu.rb
brew audit --cask --new seastwood/tap/nokcandu
brew install --cask seastwood/tap/nokcandu
```

Updates: Nokcandu's own updater keeps it current, and the cask is marked `auto_updates`, so `brew upgrade`
leaves it alone unless run with `--greedy`. Uninstall with `brew uninstall --cask nokcandu`; add `--zap` to also
remove its settings and engine cache.
