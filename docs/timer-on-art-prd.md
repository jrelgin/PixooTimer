# PRD: the timer on top of the art

**Status:** approved and built.
**Date:** December 31, 2026

## The idea

Starting a timer replaces the art with a separate timer screen. Instead, the art should
keep playing with the timer on top of it, on the Mac's TV and on the Pixoo.

## What we decided

1. **The minutes left show in the bottom right corner**, in white pixel digits on a small
   dark patch.
2. **A bright line around the edge shows how much time is left.** It starts full. What's
   left runs clockwise from the top and gets shorter.
3. **The line is a setting.** The number always shows.

## How it behaves

| Moment | Mac TV | Pixoo |
|---|---|---|
| Timer starts | Number and line appear right away over the art | Number appears within about a second on a still of the art, which starts moving once it loads |
| While it runs | Art changes every minute; Love and Skip work | Same piece as the TV, with each new minute's number |
| The line | Shrinks smoothly | Shrinks once a minute |
| Time's up | Flashes and shows 0, as today | Shows 0 and buzzes, as today |
| After, or if canceled | Number and line go away, art keeps playing | Same, once the clean art loads |

**Why the Pixoo is different:** it can't put a live timer over moving art, so the app draws
the timer into every frame before sending it. A long animation takes up to about ten
seconds to load. The app starts sending early so the number changes on time, and doesn't
start a long load just before the timer ends, so the buzz is never late.

## Details I filled in

These weren't discussed, so change any you don't like.

- **If art is off on the Pixoo:** a timer uses the full-screen timer you have now, then
  goes back to what the Pixoo was showing. Turning art off there still means no art.
- **If the TV pops up for a timer:** it shows the timer over art too, then closes as it
  does now.
- **If there's no art to show,** such as the first time without internet: the full-screen
  timer shows instead.
- **The setting:** "Show time left as a line around the edge", under Desktop Timer in
  Settings, on to begin with. The section is renamed **Timer**, since it now covers both
  screens. Changing it mid-timer shows on the Mac right away and on the Pixoo by the next
  minute.
- **Pointing at the TV:** the number moves to the top right, out of the way of Love and
  Skip. If the timer has a label, it shows above the art's title.
- **Same look on both:** the TV uses the same pixel digits as the Pixoo.

## Not included

- The big number and the bottom bar from the mockups
- Choosing the corner or the colors
- Counting down in seconds

## How we'll know it works

1. Starting, finishing and canceling a timer never stops the art on the TV.
2. The number matches on both screens, and the Pixoo's is never more than a couple of
   seconds late, even with the longest animations.
3. The number is readable over the darkest and the brightest saved pieces.
4. Love and Skip work during a timer and act on the piece that's showing.
5. The buzz and the flash come on time, including when a piece is loading.
6. With the line turned off, only the number shows, on both screens.
7. With art off on the Pixoo, timers there look and end as they do now.
8. The pop-up, quick restart and reconnecting still work as they do today.

Timing on the Pixoo has to be checked on the real one.
