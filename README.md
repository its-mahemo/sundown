<p align="center"><img src="Icon/icon-1024.png" width="160" alt="Sundown icon"></p>

# Sundown – eye break reminders for macOS

A free, open-source and privacy-friendly macOS menu bar app that reminds you to rest
your eyes.

At a screen you focus up close for hours. Sundown follows the 20-20-20 rule
by default: every 20 minutes of screen time, it blurs your screen for 20 seconds and
asks you to look at something far away. You can pick a different interval from the menu.

<p align="center"><img src="screenshot.png" width="820" alt="Sundown blurs the screen and shows a 20-second break: Give your eyes a break – look far away"></p>

## What it does

- Counts screen time. Lock your Mac or step away for 5 minutes and the timer starts
  over. Reading or watching a video still counts.
- Waits up to 2 minutes for a pause in your typing.
- Holds the break while an app uses your microphone or while you present, on a
  mirrored display or in full-screen Keynote or PowerPoint.
- Blurs every screen, so you can't keep reading. Press Esc to skip.
- Shows a new message with each break.
- From the menu you can pick the interval, pause for an hour, turn it off until you
  resume, see today's breaks and skips, and open it at login.

## Privacy

Sundown makes no network connections and asks for no permissions.

- Microphone: Sundown asks macOS whether any app is recording, the same signal behind
  the orange dot. It receives no audio.
- Keyboard and mouse: Sundown reads how many seconds have passed since your last input.
  It sees no keystrokes.

## Install

Sundown isn't notarized, so you build it yourself. You need macOS 13 or later
and the Xcode Command Line Tools (`xcode-select --install`).

    git clone https://github.com/its-mahemo/sundown.git
    cd sundown
    ./make-app.sh

The script puts `Sundown.app` in `/Applications`. Open it and choose
**Open at Login** from its menu.

## Development

    swift run Sundown --selftest   # tests the timing logic
    swift Icon/make-icon.swift     # redraws the app icon

## License

Sundown is open source under the MIT license. See [LICENSE](LICENSE).
