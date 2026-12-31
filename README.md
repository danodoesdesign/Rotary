<p align="center">
  <a href="docs/hero.gif">
    <picture>
      <source media="(prefers-reduced-motion: no-preference)" srcset="docs/hero.gif">
      <img src="docs/hero.png" width="100%" alt="In Rotary Preview, a simulated Siri Remote slides in beside a Ting FX and shows a Play/Pause press. The microphone levels are simulated.">
    </picture>
  </a>
</p>

# Rotary

Rotary lets you start Wispr Flow dictation from the button on a Native Union POP Phone.

## Features

- See when the handset is connected and check its microphone level while the menu is open.
- Choose the keyboard shortcut that the handset button sends.
- Switch to the handset for dictation and restore your previous input when capture ends.

## Run it yourself

Use macOS 26 or later and Xcode 26 or later. Connect a POP Phone over USB. For button control, install Karabiner-Elements and `SwitchAudioSource` from `switchaudio-osx`, then set Wispr Flow’s microphone to Auto-detect.

```sh
sh scripts/build-local.sh
open build/Rotary.app
```

Enable Wispr Flow in Connections. Rotary writes a Karabiner rule and a local helper script, and can change the default input. The level meter needs microphone access.

## Local development

Open `Package.swift` in Xcode or use Swift 6.2 or later. The handset and audio logic live in `RotaryCore`. The tests below use simulated inputs.

```sh
swift build
swift test --filter 'PopPhoneStateTests|WisprFlowMicSwapTests'
```

[MIT licence](LICENSE)
