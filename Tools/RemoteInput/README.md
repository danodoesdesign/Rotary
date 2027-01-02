# Siri Remote microphone

The optional local build turns the A1513 microphone into **Rotary — Siri Remote**. It needs a Mac with an Apple Development signing identity, Python 3.11 or later, pkg-config, FFmpeg development libraries (libavcodec and libavutil), and Apple’s Additional Tools for Xcode 27.3 disk image. The standard build works without any of these additions.

## Privacy and permissions

Apple’s PacketLogger sees Mac-wide Bluetooth traffic during a hold. Rotary’s signed helper forwards only matching remote voice reports in memory. Apple’s temporary Bluetooth logging profile can retain diagnostic logs and expires. Apps listening to the Rotary input can hear what you say during a hold. Your dictation app manages transcription and any history.

Obtain the tools and Bluetooth logging profile from [Apple Developer](https://developer.apple.com/bug-reporting/profiles-and-logs/). Review the profile before installing. The build verifies the disk image checksum and Apple signatures. Keep the resulting bundle and build directory private. They contain Apple software supplied by you.

## Build on your Mac

From the repository root, with the disk image unmounted, run the command below. Set `ROTARY_TOOLS_IMAGE` if your file is elsewhere.

```sh
bash scripts/build-remote-mic.sh
```

The default path is `~/Downloads/Additional_Tools_for_Xcode_27.3.dmg`. Quit Rotary when idle, back up the installed app and copy `build/mic/Rotary.app` to `/Applications`. Open it and enable the paired Siri Remote in **Settings → Detect hardware**. Wake the remote and open **Shortcuts → Mic button → Set up microphone**. Approve the background helper in System Settings if prompted. Use **Check setup** after installing or renewing the Bluetooth profile.

Turn on **Use remote microphone**. Select **Rotary — Siri Remote** in the receiving app. Hold to talk and release to mute. Leave **Shortcut while held** empty for calls or record your app’s push-to-talk shortcut. If Hex is already running with Fn as its toggle, Rotary’s Fn handler sends separate start and stop commands. The audio worker does not change Hex settings.

Without the driver, some apps can select this input, but macOS cannot use it as the system default. With the driver, **Switch system microphone while held** moves apps following System Default to the remote, then restores your previous input unless you selected another one.

## Optional system input

The signed Core Audio driver publishes a mono 16 kHz input. It can stay listed when Rotary is closed. No speaker output is added. To build it, enable the microphone in the installed app so one signed RotaryVoice worker is running. Use your own Apple development team identifier in place of the placeholder.

```sh
export ROTARY_TEAM=YOURTEAMID
bash scripts/build-microphone-driver.sh
bash scripts/install-microphone-driver.sh --check
```

The build checks the driver in an isolated host using generated samples. It does not install anything. To install, finish calls and recordings, quit Rotary and wait for the helper to exit. Run `bash scripts/install-microphone-driver.sh --install`. It asks for administrator approval and refuses to overwrite an existing driver. If the device does not appear in Sound → Input, restart your Mac when convenient. Reopen Rotary and check the input with a short hold.

## Removal

Turn off the remote microphone and choose **Remove helper** under microphone setup. Remove the Bluetooth logging profile separately in System Settings. To remove the driver, choose another input, quit Rotary, wait for the helper to exit and run `bash scripts/install-microphone-driver.sh --remove` with the same team identifier. The script moves the verified driver outside the active directory and prints its backup path. It does not restart audio services.
