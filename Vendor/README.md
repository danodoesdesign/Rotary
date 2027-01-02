# Sources and licences

Rotary has no external Swift package dependencies, Git submodules or sibling checkout requirements. Both app targets use the same sources. The signed Preview also includes the licence notices under `Contents/Resources/Licenses`.

- **BarKit** and **BarKitDevices** are ordinary Swift targets under [BarKit/Sources](BarKit/Sources). The two directories and [MIT licence](BarKit/LICENSE) come from the exact public BarKit commit in [REVISION](BarKit/REVISION). Only the linked products are included. The legacy `MenuBarUI` names forward to these components. BarKit’s optional hotkey monitor and example apps are excluded.
- **iRemote** v1.0.1 at [the pinned revision](iRemote/REVISION) was the starting reference for remote work. Its [MIT notice](iRemote/LICENSE) is preserved. The A1513 button implementation is in [RotaryCore](../Sources/RotaryCore/SiriRemote) and [RotaryUI](../Sources/RotaryUI/RemotePanel.swift). It uses parsed consumer controls. The optional voice helper is built locally. No Apple tools or FFmpeg binaries are included in this repository.
- **Radio sounds** are embedded locally. [Source credits and CC0 details](../Sources/RotaryCore/Radio/Sounds/SOURCES.md) travel with the source.

Karabiner-Elements and SwitchAudioSource remain separately installed tools used by the optional POP Phone integration. Neither is needed to compile Rotary or to use Siri Remote shortcuts. Dictation apps are user-selected destinations for keystrokes.

## Updating the BarKit snapshot

Make shared UI changes and run the gallery and tests in BarKit first. Export the committed `LICENSE`, `Sources/BarKit` and `Sources/BarKitDevices` with `git archive` to a new empty directory and record the full commit in `REVISION`. Review the difference against the bundled files, including removals. Update the corresponding linker settings in the root manifest if they changed.

From the root of Rotary, regenerate the inventory after reviewing the files.

```sh
(
  cd Vendor/BarKit
  export LC_ALL=C
  find . -type f -print | sed 's|^\./||' | sort | while read -r file; do
    shasum -a 256 "$file"
  done
) > scripts/BarKit.sha256
sh scripts/check-barkit.sh
swift test --disable-automatic-resolution --no-parallel
```

For a clean build check, export Rotary’s Git tree to an empty folder with no neighbouring BarKit checkout. Run the inventory check and `swift build --disable-automatic-resolution` there.
