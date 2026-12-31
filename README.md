# PixooTimer

A macOS menu bar app that displays a visual countdown timer on your [Divoom Pixoo 64](https://divoom.com/products/pixoo-64) LED display.

![Timer Display](https://img.shields.io/badge/Platform-macOS%2014%2B-blue)

## Features

- **Menu bar timer** - Quick access to preset durations (5, 10, 15, 25, 45 minutes)
- **Pixoo 64 integration** - Displays timer on your LED panel, on top of your art or full screen
- **Time left at a glance** - A line around the art that shrinks, or a pie chart on the full-screen timer
- **A little TV on your Mac** - A floating window that plays your art with the timer on top, with or without the Pixoo
- **Timer labels** - Note what a timer is for; hover the timer on the TV to see it, and it reappears when time's up
- **Art mode** - Plays the pixel art you've saved, and finds new pieces that suit your taste
- **Completion alerts** - Buzzer on Pixoo or customizable system sounds on Mac

## Screenshots

On top of art, the timer displays:
- The minutes left in the bottom right corner
- A bright line around the edge, which you can turn off in Settings

With art off on the Pixoo, the full-screen timer displays:
- Bright cyan → electric blue → vivid purple gradient as time progresses
- Darker pie chart that shrinks clockwise from 12 o'clock
- Large, readable minute count centered on the display

## Requirements

- macOS 14.0 (Sonoma) or later
- Divoom Pixoo 64 on the same network (optional)

## Setup

1. Build and run in Xcode
2. Click the timer icon in the menu bar
3. Go to **Settings** and enter your Pixoo 64's IP address
4. Click **Test Connection** to verify

To find your Pixoo's IP address, open the Divoom app → Device → Settings.

## Usage

- Click the menu bar icon to select a timer duration
- The timer appears on your Pixoo (or on the TV window on your Mac)
- When complete, the Pixoo buzzes or Mac plays your selected sound
- Click **Cancel Timer** to stop early

### Labels

Pick **Start with Label…** to say what a timer is for. The label is hidden until
you hover the timer on the TV, and comes back as a card you dismiss when time's up.

Turn on **Settings → Timer Labels → Ask what the timer is for** to be asked every
time instead, and turn either the hover reveal or the end-of-timer card off there.

### The TV

The Mac has its own little TV: a floating window that plays pixel art, with the timer on
top while one is running. Pick **Open TV** to turn it on, with or
without a Pixoo. Drag it anywhere, and drag an edge to resize it.

Point at it for **Love**, **Skip**, the piece's title and a close button.

If the TV is closed and the Pixoo is unreachable, it pops up for a timer and closes when
the timer ends. Turn on **Settings → Timer → Always show desktop timer** to have
it pop up alongside the Pixoo too.

### Art mode

Pick **Play Art on Pixoo**, or open the TV, for a pixel art station. It shows a piece every
minute: mostly ones you've saved, with something new from Divoom's gallery every third
one. When both are on, they show the same piece. No account is needed.

- **♡ Love** saves a piece, so it keeps coming back
- **Skip** moves on, and a new piece you skip won't return

New pieces are chosen by popularity and by how much they look like what you've saved,
using your Mac's built-in image recognition. It starts judging after five saves and five
skips, and what you save and skip stays on your Mac. Divoom's gallery has no official
API, so finding new art may stop working if they change it; saved pieces keep playing.

Art keeps playing while a timer runs, with the timer on top. The Pixoo can't layer the two
itself, so the timer is drawn into each piece before it's sent, and the number and line
there move once a minute. Turn the line off with **Settings → Timer → Show time left as a
line around the edge**. With art off on the Pixoo, a timer fills its screen instead.

Changing the channel in the Divoom app turns art off on the Pixoo; the TV keeps playing.

## How It Works

The app communicates with the Pixoo 64 via its local HTTP API:
- Renders 64x64 RGB frames with the timer display
- Sends each piece of art once, or the full-screen timer every 5 seconds
- Saves and restores your previous Pixoo channel when done

## License

MIT
