<p align="center">
  <a href="docs/hero.gif">
    <picture>
      <source media="(prefers-reduced-motion: no-preference)" srcset="docs/hero.gif">
      <img src="docs/hero.png" width="100%" alt="In Rotary, a simulated Siri Remote slides in beside a Ting FX and shows a Play/Pause press. The microphone levels are simulated.">
    </picture>
  </a>
</p>

# Rotary

Use a handset button, a squeeze or a remote to send keyboard shortcuts on your Mac. Rotary lives in the menu bar and can switch your microphone while you talk.

## Choose your hardware

Open **Settings → Detect hardware**. New installations look for the two wired devices. Siri Remote detection is off until you select it. Upgrades keep existing remote shortcuts and mic setups. Uncheck a device to stop watching it without losing its shortcuts.

| Hardware | Control | Connection |
| --- | --- | --- |
| Native Union POP Phone | Press or hold the handset button | USB |
| teenage engineering EP-2350 Ting FX or FX-MIC | Squeeze the handle | Analogue output through a compatible USB audio input |
| Apple Siri Remote A1513 | Assign shortcuts to the buttons macOS reports | Bluetooth, opt-in |

Rotary follows the most recently connected wired device. Use the three dots to choose between enabled models or select the finish of your Ting. A paired remote appears alongside the wired device when it wakes.

## Build and run

Use macOS 26 or later with Xcode 26 or later. The standard app builds offline with the included BarKit sources. It supports wired hardware and remote button shortcuts. The [optional microphone build](Tools/RemoteInput/README.md) adds audio from the remote.

```sh
sh scripts/build-local.sh
open build/Rotary.app
```

Choose **Shortcuts** and record the keys your app uses. Allow Accessibility access when needed. For temporary microphone switching, set your app to follow the system input. To keep a particular microphone in an app, select it there instead.

## POP Phone

Install Karabiner-Elements and the `SwitchAudioSource` command from `switchaudio-osx` for button control. Rotary writes a Karabiner rule and a local helper script. Assign the same shortcut to successive presses or choose separate start and stop shortcuts.

For a hold, Rotary listens for the click when you release the button. The handset mutes its own microphone while pressed, so use another input for this mode. The waveform uses the handset microphone while the menu is open.

## Ting FX and FX-MIC

Connect the Ting’s line output to a compatible USB audio input. A direct connection to a MacBook headphone output does not provide an input. Rotary sees the adapter and listens for the squeeze while the Ting is selected. The orange microphone indicator may stay on. The regular app does not save the audio.

Choose **Press once**, **Hold** or **Start and end**. The release click lets you pause mid-sentence. If Rotary misses the click, squeeze again or wait for the timeout. Turning off **Wait for the release click** ends the hold after 1.5 seconds of silence. Optional [radio sounds](Sources/RotaryCore/Radio/Sounds/SOURCES.md) mark the start and end of a squeeze.

## Siri Remote

Pair a first-generation A1513, enable it in Settings and press Menu to wake it. Open its Bluetooth button to assign a shortcut. **Press** sends it on release. **Hold** keeps it down until you let go. Once you assign a supported button, Rotary may take exclusive control of the remote and silence unassigned buttons. Disable detection to give control back to macOS.

The standard build uses the microphone selected in your app. For push-to-talk through the remote itself, see the [local microphone setup and privacy notes](Tools/RemoteInput/README.md). The remote sends audio only while the mic button is held. Other Siri Remote generations, the touch surface and infrared control are outside the supported set.

## Rotary Preview

```sh
sh scripts/build-preview.sh
open "build/Rotary Preview.app"
```

Preview has separate settings and simulated devices. It also works with real hardware and can temporarily take over the POP Phone button. Quit Preview before using the same device in Rotary. The guided Ting test saves audio locally under `~/Library/Application Support/Rotary Preview/Squeeze tests/`. Treat those files as private.

## Development

```sh
sh scripts/check-barkit.sh
swift test --disable-automatic-resolution --no-parallel
```

[Sources and licences](Vendor/README.md) · [MIT licence](LICENSE)
