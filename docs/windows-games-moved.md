# Windows games moved to Nokcandu-Launcher

Starting with version 0.17, Nokcandu is a controller remapper and streaming client. Installing, running, fixing,
updating and moving Windows games (Wine engines, game stores, recipes, game fixes, storage and game settings) moved
to [Nokcandu-Launcher](https://github.com/seastwood/Nokcandu-Launcher), a separate app that continues that part of Nokcandu.

Keeping the two apart makes Nokcandu smaller, faster to build and easier to keep stable. Wine and game-store
support changes often and needs a lot of upkeep that people who only remap controllers or stream don't need.

## What happens to existing games

The update deletes, moves or rewrites nothing.

- **Game apps** made by Nokcandu stay where they are (usually `~/Applications/Nokcandu Games`). Each one carries
  its own Wine engine and helper, so it still opens from Finder, the Dock or Launchpad like any Mac app.
- **Saves and game settings** stay inside each game app and its Windows environment, unchanged.
- **Nokcandu's saved game data** (library records, recipes, downloaded runtimes in
  `~/Library/Application Support/Nokcandu`) stays on disk. Nokcandu 0.17 doesn't read it. Nokcandu-Launcher or an older
  Nokcandu can.
- **Controller profiles still work in these games.** Nokcandu recognises a game app's helper when the game is in
  front and applies your profiles as before. A game that runs a profile of its own keeps it (see
  [Launcher connection](launcher-connection.md)).

The first time 0.17 opens on a Mac that had Windows games (game apps in the usual folders, game library records, or
the Games feature turned on), it shows one notice explaining this, with links to Nokcandu-Launcher and this page. It
doesn't appear again.

## What Nokcandu no longer does

Game installation and the installer window, game stores (Steam, GOG, Epic, Amazon, EA, Ubisoft, Battle.net), Wine
engine downloads and updates, game fixes and recipes, game restore points, the change history, storage and moving
games, per-game settings pages, per-game controller and keyboard choices, game crash reports, Discord presence and
game-profile sharing. The Games tab and the Games feature choice are gone, and Settings has no Storage, Accounts or
Advanced tabs any more.

Keyboard layouts stay, for streams. Controller profiles apply to Mac apps and streams as before, and to launcher
games through the launcher connection. The pad "default for all games" setting went with the games. A profile set
to apply everywhere, a per-app rule or a controller's own profile covers the same need.

## Settings carried over

- The saved feature choice drops "Games". Someone who had shown only Games sees every remaining feature instead of
  an empty window.
- Ignored update notices for engines, fixes and store games are skipped. Ignored app versions are kept.
- Controller profiles, keyboard layouts, routines, stream hosts and their settings are unchanged.

## Undo

- To keep managing games in one app, install Nokcandu-Launcher. It reads the same game apps and saved data.
- To go back to the combined app, install Nokcandu 0.16.x from the
  [releases page](https://github.com/seastwood/Nokcandu/releases), or use Settings › Updates › Restore Previous
  Version if 0.16 was the version installed before. Nothing has to be restored by hand: 0.17 didn't change any
  game data.
