#!/usr/bin/env python3
"""
Play a video file on an SSD1306 128x64 OLED through the Tiny Tapeout chip.

Wiring: USB-UART adapter (3.3 V) TX -> chip ui[3], GND -> GND.
Chip ui[2] sets the speed: 0 = 1000000 baud (default here), 1 = 115200 (use --baud 115200).

Install:  pip install pyserial opencv-python numpy
Run:      python video_to_oled.py myvideo.mp4 --port COM5          (Windows)
          python video_to_oled.py myvideo.mp4 --port /dev/ttyUSB0  (Linux/macOS)
Options:  --baud 1000000|115200   --fps 30   --invert   --loop
"""

import argparse
import time

import cv2
import numpy as np
import serial

W, H = 128, 64

CMD, DATA, ESC = 0x7E, 0x7F, 0x7D

SSD1306_INIT = [
    0xAE,        # display off
    0xD5, 0x80,  # clock divide
    0xA8, 0x3F,  # multiplex 64
    0xD3, 0x00,  # display offset 0
    0x40,        # start line 0
    0x8D, 0x14,  # charge pump on
    0x20, 0x00,  # horizontal addressing mode
    0xA1,        # segment remap
    0xC8,        # COM scan direction
    0xDA, 0x12,  # COM pins
    0x81, 0xCF,  # contrast
    0xD9, 0xF1,  # pre-charge
    0xDB, 0x40,  # VCOMH
    0xA4,        # display follows RAM
    0xA6,        # normal (not inverted)
    0xAF,        # display on
]

SET_WINDOW = [0x21, 0, W - 1, 0x22, 0, H // 8 - 1]

BAYER4 = (np.array([[0, 8, 2, 10],
                    [12, 4, 14, 6],
                    [3, 11, 1, 9],
                    [15, 7, 13, 5]]) + 0.5) * 16


def escape(data):
    out = bytearray()
    for b in data:
        if b in (ESC, CMD, DATA):
            out.append(ESC)
        out.append(b)
    return out


def command(cmds):
    return bytes([CMD]) + escape(cmds)


def frame_to_bytes(frame, invert=False):
    """Resize, letterbox, dither to 1 bit and pack into SSD1306 page order."""
    grey = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
    h, w = grey.shape
    scale = min(W / w, H / h)
    nw, nh = max(1, int(w * scale)), max(1, int(h * scale))
    small = cv2.resize(grey, (nw, nh), interpolation=cv2.INTER_AREA)
    canvas = np.zeros((H, W), dtype=np.uint8)
    y0, x0 = (H - nh) // 2, (W - nw) // 2
    canvas[y0:y0 + nh, x0:x0 + nw] = small

    threshold = np.tile(BAYER4, (H // 4, W // 4))
    bits = canvas > threshold
    if invert:
        bits = ~bits

    # SSD1306: 8 pages of 8 rows; each byte is one column, LSB = top row
    pages = bits.reshape(H // 8, 8, W)
    weights = (1 << np.arange(8)).reshape(1, 8, 1)
    packed = (pages * weights).sum(axis=1).astype(np.uint8)
    return packed.flatten().tobytes()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("video")
    ap.add_argument("--port", required=True)
    ap.add_argument("--baud", type=int, default=1000000)
    ap.add_argument("--fps", type=float, default=30)
    ap.add_argument("--invert", action="store_true")
    ap.add_argument("--loop", action="store_true")
    args = ap.parse_args()

    ser = serial.Serial(args.port, args.baud)
    ser.write(command(SSD1306_INIT))
    ser.flush()
    time.sleep(0.1)

    # Rough link limit: 10 bits per byte, ~1060 bytes per frame
    max_fps = args.baud / 10 / 1060
    fps = min(args.fps, max_fps)
    print(f"Link allows about {max_fps:.0f} fps; playing at {fps:.0f} fps")

    while True:
        cap = cv2.VideoCapture(args.video)
        if not cap.isOpened():
            raise SystemExit(f"Could not open {args.video}")
        src_fps = cap.get(cv2.CAP_PROP_FPS) or 30
        step = max(1, round(src_fps / fps))
        n = 0
        next_t = time.time()
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            n += 1
            if n % step:
                continue
            packet = command(SET_WINDOW) + bytes([DATA]) + escape(frame_to_bytes(frame, args.invert))
            ser.write(packet)
            next_t += step / src_fps
            delay = next_t - time.time()
            if delay > 0:
                time.sleep(delay)
        cap.release()
        if not args.loop:
            break

    ser.close()


if __name__ == "__main__":
    main()
