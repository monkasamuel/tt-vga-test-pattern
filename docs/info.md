## How it works

**Video to OLED (main feature).** A PC sends a video over UART (8N1) on `ui[3]`; the chip forwards every byte to an SSD1306 128x64 SPI OLED at about 6.3 MHz. The OLED keeps the frame in its own memory, so the chip needs no RAM. At 1 Mbaud a full frame takes about 11 ms, enough for 30 fps or more. `ui[2]` sets the speed: 0 = 1000000 baud, 1 = 115200 baud (25.175 MHz clock).

UART byte protocol:

| Byte | Meaning |
| --- | --- |
| 0x7E | Following bytes are OLED commands |
| 0x7F | Following bytes are pixel data |
| 0x7D | Escape: send the next byte as-is |
| Other | Sent straight to the OLED |

**Lab tools on VGA** (640x480 @ 60 Hz, Tiny VGA PMOD). `ui[1:0]` picks the screen:

| ui[1:0] | Screen |
| --- | --- |
| 00 | Animated test pattern |
| 01 | Logic probe: top half = `ui[6]`, bottom half = `ui[7]`. Green = high, red = low, flashing yellow tab = toggled in the last frame |
| 10 | Frequency meter on `ui[6]`: edges per second as 16 binary blocks, MSB on the left; red bar = 65535 Hz or more |
| 11 | Colour bars |

**Frequency logging over UART.** Every second the chip sends the frequency reading on `uio[2]` as text, for example `F6022` (hex, here 24610 Hz) followed by a new line. `O` replaces `F` when the input is too fast to count. Same baud rate as RX, so any serial terminal can log it.

**Audio probe** on `uio[7]` for a buzzer or piezo: a high tone while `ui[6]` is high, a low tone if it toggled during the last frame, silent while low.

**Signal generator** on `uio[6]`, always running. `ui[5:4]`: 00 about 24.6 kHz, 01 about 6.1 kHz, 10 about 1.5 kHz, 11 about 384 Hz.

## How to test

1. OLED (SSD1306 SPI, 3.3 V): CS = `uio[0]`, D1/SDA = `uio[1]`, D0/SCK = `uio[3]`, DC = `uio[4]`, RES = `uio[5]`, plus VCC and GND.
2. 3.3 V USB-UART adapter: TX to `ui[3]`, GND to GND. Nothing else may drive `ui[3]`.
3. Select the design, set the clock to 25.175 MHz, `ui[2]` = 0, and reset.
4. PC: `pip install pyserial opencv-python numpy`, then `python host/video_to_oled.py video.mp4 --port <port> --loop`.
5. Frequency log: connect the adapter's RX to `uio[2]` and open a serial terminal at the same baud rate.
6. Self-test: wire `uio[6]` to `ui[6]`, set `ui[1:0]` = 10 and `ui[5:4]` = 00. After about two seconds the blocks read 24610 (binary 0110 0000 0010 0010) and the serial terminal shows `F6022`.

## External hardware

SSD1306 128x64 SPI OLED, 3.3 V USB-UART adapter, Tiny VGA PMOD and VGA monitor, jumper wire, optional buzzer or piezo.
