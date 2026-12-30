# Sleep screen cover: a KOReader plugin

Lets the user long-press an image inside a book to use it as that book's sleep screen cover. See `README.md` for what users see.

- `main.lua`: entry point. Loads the two modules below, and adds the settings menu.
- `sleepscreencover_picker.lua`: long-press menu, saving and restoring covers. Everything that depends on KOReader internals.
- `sleepscreencover_updater.lua`: self-update from GitHub releases. Independent from the picker.
- `tests/`: runs the plugin inside a real KOReader. Not shipped in releases.

## Get the source of what users run

Work against real source code, not memory: KOReader's internals are undocumented and change between versions, and other plugins patch them.

1. Find out the **KOReader version** and the **other plugins** (with versions) on the user's device. Use what they tell you, and ask if it matters and they have not said. The known setup is KOReader v2026.07.2 with Simple UI 3.2.1, on touchscreen Kindles.
2. Fetch them if `tests/.cache` does not have them already:

   ```bash
   tests/setup.sh
   ```

   For another setup, list **all** the plugins the user has, as `owner/repo@tag`. Search GitHub for the repository of any plugin they mention, and check that it is the right one before using it. If the user's setup has changed for good, also update the defaults in `tests/setup.sh`, and the versions here and in `README.md`.

   ```bash
   KOREADER_VERSION=v2026.07.2 PLUGINS="doctorhetfield-cmd/simpleui.koplugin@3.2.1 owner/other.koplugin@v1.0" tests/setup.sh
   ```

3. Read the code you are about to rely on:
   - `tests/.cache/koreader-<version>/`: KOReader. Start with `frontend/ui/screensaver.lua`, `frontend/ui/widget/imageviewer.lua`, `frontend/apps/reader/modules/readerhighlight.lua`, `frontend/apps/filemanager/filemanagerbookinfo.lua` and `frontend/docsettings.lua`.
   - `tests/.cache/plugins/<name>@<version>/`: the other plugins. Check whether they patch the same things as we do.

`tests/.cache` is git-ignored, takes about 1.5 GB after a test run, and can be deleted at any time.

## Test

Run the tests before every commit that changes Lua code. They take about 40 seconds, and need macOS.

```bash
tests/run.sh                # everything, offline
tests/run.sh picker library # only some cases
tests/run.sh live_update    # after a release: updates from the real GitHub release
```

- `tests/driver.lua` is installed as a plugin in the KOReader under test. It sends gestures, taps buttons and reads the sleep screen's pixels. `tests/scenarios/` has the scenarios, and `run_case` in `tests/run.sh` maps cases to them.
- Logs and screenshots are in `tests/.cache/runs/<case>/`. Look at the screenshots after changing anything visible.
- The `break_*` cases simulate KOReader changing in incompatible ways. Add one for each new KOReader API we depend on.
- Set `W` and `H` for another screen size, such as `W=1236 H=1648 tests/run.sh menu_reader`.
- KOReader only publishes macOS builds as nightlies, so the tests run the wanted version's Lua code on the latest nightly's native libraries. This is not a Kindle: tell the user what was not tried on a device.

## Rules

- **Never break KOReader.** If KOReader changes, the plugin must turn into a no-op: images open, the sleep screen works and the settings menu opens as if it was not installed. Wrap our code in `pcall` wherever KOReader calls it, always call the original function we hook, and only patch instances, never KOReader's classes.
- **Keep the updater independent.** It is how users get a fix when the picker is broken. It must not require the picker, and should only use long-standing KOReader APIs.
- **Do not use `sorting_hint`** for the menu: KOReader fails to build its whole menu when the hinted entry does not exist.
- Covers are saved with KOReader's own custom cover feature, so they keep working without the plugin. Do not patch the sleep screen.
- Keep the plugin a flat folder: the updater only extracts top-level files.
- Module names start with `sleepscreencover_`, as all plugins share one `package.path`.
- Follow KOReader's coding style: 4 spaces, `_()` around user-visible text, comments that explain why.

## Release

Installed copies update themselves from the latest release, so a release reaches users within a day.

1. Run the tests.
2. Set `version` in `_meta.lua`, and commit.
3. Tag and push: `git tag v1.2.3 && git push origin main v1.2.3`. GitHub Actions (`.github/workflows/release.yml`) builds the ZIP and publishes the release. It fails if the tag and `_meta.lua` differ.
4. Run `tests/run.sh live_update`.

Changes to tests or documentation do not need a release.
