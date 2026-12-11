## How it works

The design generates standard 640x480 @ 60 Hz VGA timing from a 25.175 MHz clock: a horizontal counter (800 pixels per line) and a vertical counter (525 lines per frame), with active-low HSYNC and VSYNC pulses. A frame counter animates the patterns.

Each pixel gets a 6-bit colour (2 bits each for red, green and blue), chosen by `ui[1:0]`:

| ui[1:0] | Pattern |
| --- | --- |
| 00 | Animated XOR pattern |
| 01 | Colour bars |
| 10 | Checkerboard |
| 11 | Moving diagonal stripes |

## How to test

1. Plug a Tiny VGA PMOD into the output PMOD and connect a VGA monitor.
2. Select this design and set the clock to 25.175 MHz (25 MHz also works on most monitors).
3. Reset the design, then use the first two input switches to change pattern.

## External hardware

Tiny VGA PMOD and a VGA monitor.
