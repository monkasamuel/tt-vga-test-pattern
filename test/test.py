# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

H_TOTAL = 800
H_SYNC = 96


@cocotb.test()
async def test_project(dut):
    dut._log.info("Start")

    # 25 MHz pixel clock (40 ns period)
    clock = Clock(dut.clk, 40, unit="ns")
    cocotb.start_soon(clock.start())

    # Reset
    dut._log.info("Reset")
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 1)

    dut._log.info("Check HSYNC pulse width over one full line")
    low_cycles = 0
    for _ in range(H_TOTAL):
        await ClockCycles(dut.clk, 1)
        hsync = (int(dut.uo_out.value) >> 7) & 1
        if hsync == 0:
            low_cycles += 1

    assert low_cycles == H_SYNC, f"HSYNC low for {low_cycles} cycles, expected {H_SYNC}"

    # Bidirectional pins must stay as inputs
    assert int(dut.uio_oe.value) == 0
