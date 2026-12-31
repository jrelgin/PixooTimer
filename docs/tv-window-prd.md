# PRD: a little TV on the Mac

**Status:** approved and built.
**Date:** December 31, 2026

## The problem

Art mode only works when the Pixoo answers. Away from it, you get no art at all, and
the only thing the Mac can show is a small timer window. Saving or skipping a piece
means opening the menu bar, which is a pain.

## What we're making

A small window on the Mac that works like a TV. If a timer is running, it shows the
timer. If not, it shows art: the same mix of saved pieces and new finds the Pixoo gets.
It replaces today's timer window, so there's only ever one.

## What we decided

1. **The TV can be open anytime**, with or without the Pixoo.
2. **If the TV is closed and you start a timer without the Pixoo, the TV pops up and
   then closes when the timer ends.** If it was already open, it stays open and goes
   back to the art.
3. **It's just the picture:** a square with rounded corners and no frame. You can drag
   it and resize it, and it remembers both.
4. **Pointing at the art shows** Love, Skip, the title, the artist and a close button.
5. **The TV and the Pixoo turn on separately.** Opening the TV never changes what the
   Pixoo is showing. When both are playing art, they show the same piece.

## How it behaves

| Situation | TV open | TV closed |
|---|---|---|
| No timer, Pixoo playing art | Same piece as the Pixoo | Pixoo plays as it does today |
| No timer, Pixoo showing something else | TV plays art, Pixoo is left alone | Nothing plays |
| No timer, Pixoo not connected | TV plays art by itself | Art pauses |
| Timer running, Pixoo connected | Timer on both | Timer on the Pixoo only |
| Timer running, Pixoo not connected | Timer on the TV, then back to art | TV pops up, then closes |

**When the Pixoo reconnects:** if art was on for the Pixoo, it picks up the piece the TV
is showing. The Pixoo takes up to about ten seconds to load a piece, so it can run a
little behind the TV.

**Love and Skip** do the same thing everywhere. Skipping on the TV also skips on the
Pixoo when both are playing.

## Details I filled in

These weren't discussed, so change any you don't like.

- **Opening it:** the menu gets **Open TV** and **Close TV**. The existing art items
  become **Play Art on Pixoo** and **Stop Art on Pixoo**, so it's clear which is which.
- **Size:** it opens at 256 points square, about twice as wide as today's timer. It
  resizes in steps so the pixels stay sharp.
- **Pop-up timer:** it uses the TV's size and position, so the timer will be bigger than
  it is now.
- **Timer look:** the same design as today, scaled up. Pointing at it shows the label and
  a close button. Canceling a timer stays in the menu.
- **Closing the TV during a timer:** the timer keeps running and the TV stays closed
  until you open it or start another timer.
- **Quitting:** if the TV was open when you quit, it opens again next time.
- **"Always show desktop timer":** this setting stays. With it on, the TV also pops up
  for timers when the Pixoo is connected.
- **Changing the Pixoo's channel by hand:** this still turns off art on the Pixoo, but
  the TV keeps playing.
- **When the Mac's screen sleeps:** the TV's art waits, so new finds aren't used up while
  nobody's looking.
- **No internet:** the TV plays the saved pieces already downloaded to the Mac.

## Bugs to fix along the way

- **New finds get lost.** Away from the Pixoo, the app loads a new piece every 30
  seconds and drops it unseen. Instead, it should hold its piece until something can
  show it.
- **A quick restart gets canceled.** Starting a timer within a few seconds of the last
  one ending, such as with the restart button, cancels the new timer. It would also
  close the TV on you.

## Not included

- The Raspberry Pi hub, watching from another device, and a phone page
- A Back button, full screen and sound
- Any change to how new art is chosen

## How we'll know it works

1. With the Pixoo unreachable, the TV plays art, changes piece every minute and brings
   in something new every third piece.
2. With the TV closed and no Pixoo, nothing is downloaded and no finds are lost.
3. Every row of the table above behaves as written, including the change back to art
   when a timer ends.
4. Love and Skip on the TV are remembered after the app restarts.
5. When the Pixoo reconnects, it shows the TV's current piece.
6. Opening or closing the TV never changes what's on the Pixoo.
7. A timer started right after another one ends keeps running.
8. The TV's size, position and open state survive a restart, and it comes back on
   screen if a display is unplugged.
9. Timers on the Pixoo work the same as before.

Most of this can be checked with a stand-in for the Pixoo. The reconnect check and a full
timer also need a run on the real one.
