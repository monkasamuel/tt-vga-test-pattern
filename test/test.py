# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge

H_TOTAL = 800
H_SYNC = 96
BAUD_DIV = 25  # ui[2] = 0 -> 1 Mbaud at 25.175 MHz


async def reset(dut, ui):
    clock = Clock(dut.clk, 40, unit="ns")
    cocotb.start_soon(clock.start())
    dut.ena.value = 1
    dut.ui_in.value = ui
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 10)


async def uart_send(dut, byte, ui_base):
    async def bit(v):
        dut.ui_in.value = (ui_base & ~0x08) | (v << 3)
        await ClockCycles(dut.clk, BAUD_DIV)

    await bit(0)
    for i in range(8):
        await bit((byte >> i) & 1)
    await bit(1)


async def spi_capture(dut, out):
    """Record (dc, byte) for every byte sent to the OLED."""
    cur, nbits, last_sck = 0, 0, 0
    while True:
        await RisingEdge(dut.clk)
        u = int(dut.uio_out.value)
        cs, mosi, sck, dc = u & 1, (u >> 1) & 1, (u >> 3) & 1, (u >> 4) & 1
        if cs:
            cur, nbits = 0, 0
        elif sck and not last_sck:
            cur = ((cur << 1) | mosi) & 0xFF
            nbits += 1
            if nbits == 8:
                out.append((dc, cur))
                cur, nbits = 0, 0
        last_sck = sck


@cocotb.test()
async def test_vga_hsync(dut):
    await reset(dut, 0x08)
    low = 0
    for _ in range(H_TOTAL):
        await ClockCycles(dut.clk, 1)
        if ((int(dut.uo_out.value) >> 7) & 1) == 0:
            low += 1
    assert low == H_SYNC, f"HSYNC low for {low} cycles, expected {H_SYNC}"
    assert int(dut.uio_oe.value) == 0xFF


@cocotb.test()
async def test_uart_to_oled(dut):
    ui_base = 0x08  # 1 Mbaud, RX idle high
    await reset(dut, ui_base)
    got = []
    cocotb.start_soon(spi_capture(dut, got))

    for b in [0x7E, 0xAE, 0xD5, 0x80, 0x7F, 0x01, 0x7D, 0x7E, 0x55, 0x7D, 0x7D, 0xFF, 0x7E, 0x21]:
        await uart_send(dut, b, ui_base)
    await ClockCycles(dut.clk, 500)

    expected = [(0, 0xAE), (0, 0xD5), (0, 0x80), (1, 0x01), (1, 0x7E),
                (1, 0x55), (1, 0x7D), (1, 0xFF), (0, 0x21)]
    assert got == expected, f"got {got}"
