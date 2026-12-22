// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: state port (halt, read and write of every state element) (PLAN 7.8 M2)
// Toaplan1 Phase 8 boot alignment: boot_rst holds the sample clock at 0
/*******************************************************************************
#   +html+<pre>
#
#   FILENAME: opl3.sv
#   AUTHOR: Greg Taylor     CREATION DATE: 24 Feb 2015
#
#   DESCRIPTION:
#
#   CHANGE HISTORY:
#   24 Feb 2015        Greg Taylor
#       Initial version
#
#   Copyright (C) 2014 Greg Taylor <gtaylor@sonic.net>
#
#   This file is part of OPL3 FPGA.
#
#   OPL3 FPGA is free software: you can redistribute it and/or modify
#   it under the terms of the GNU Lesser General Public License as published by
#   the Free Software Foundation, either version 3 of the License, or
#   (at your option) any later version.
#
#   OPL3 FPGA is distributed in the hope that it will be useful,
#   but WITHOUT ANY WARRANTY; without even the implied warranty of
#   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#   GNU Lesser General Public License for more details.
#
#   You should have received a copy of the GNU Lesser General Public License
#   along with OPL3 FPGA.  If not, see <http://www.gnu.org/licenses/>.
#
#   Original Java Code:
#   Copyright (C) 2008 Robson Cozendey <robson@cozendey.com>
#
#   Original C++ Code:
#   Copyright (C) 2012  Steffen Ohrendorf <steffen.ohrendorf@gmx.de>
#
#   Some code based on forum posts in:
#   http://forums.submarine.org.uk/phpBB/viewforum.php?f=9,
#   Copyright (C) 2010-2013 by carbon14 and opl3
#
#******************************************************************************/
`timescale 1ns / 1ps
`default_nettype none

module opl2_fpga
    import opl2_pkg::*;
(
    input wire clk, // opl3 master clk
    input wire clk_host, // if different from clk, set INSTANTIATE_MASTER_HOST_CDC to 1
    input wire clk_dac, // only used if INSTANTIATE_SAMPLE_DAC_CDC is set
    input wire ic_n, // reset, clk_host domain
    input wire boot_rst, // core reset, clk domain: sample clock held at 0 (Phase 8)
    input wire cs_n, // clk_host domain
    input wire rd_n, // clk_host domain
    input wire wr_n, // clk_host domain
    input wire address, // clk_host domain
    input wire [REG_FILE_DATA_WIDTH-1:0] din, // clk_host domain
    output logic [REG_FILE_DATA_WIDTH-1:0] dout, // clk_host domain
    output logic sample_valid, // clk domain: if INSTANTIATE_SAMPLE_DAC_CDC ? clk_audio : clk
    output logic signed [DAC_OUTPUT_WIDTH-1:0] sample, // clk domain: if INSTANTIATE_SAMPLE_DAC_CDC ? clk_audio : clk
    output logic [NUM_LEDS-1:0] led, // master clk domain
    output logic irq_n, // clk_host domain
    // M2 state port, clk domain (with clk_host = clk). Words of 32 bits:
    //   000-0FF registers at their address, as stored (01 D5, 02, 03, 04 D6 D5 D1 D0, 08 D6, 20-35, 40-55, 60-75,
    //           80-95, A0-A8, B0-B8 D5-D0, BD, C0-C8 D3-D0, E0-F5 D1-D0; others 0); a write acts as a register write
    //   100-111 envelope {state[12:9], level[8:0]}, 120-131 phase accumulator, 140-151 feedback {older, newer} (per slot)
    //   160 envelope timer, 161 {eg_state, eg_add, eg_timer_lo}, 162 tremolo {first, sample count, position},
    //   163 vibrato counter, 164 noise, 165 {tc, hh} phase, 166/167 timer 1/2 {count[23:16], tick}, 168 {ft2, ft1},
    //   169 sample clock (read only), 16A last sample (a write re-sends it to the DAC side), 16B address latch
    input wire ss_halt, // halt at the next idle point of the sample clock; held until released
    output logic ss_frozen, // halted: no sample, no timer tick; reads and writes act only now
    input wire [8:0] ss_a,
    input wire ss_we, // one clock per word
    input wire [31:0] ss_d,
    output logic [31:0] ss_q = 0 // word ss_a, 3 clocks after ss_a settles
);
    logic reset;
    logic sample_clk_en;
    opl2_reg_wr_t opl2_reg_wr;
    opl2_reg_wr_t host_reg_wr;
    logic [REG_FILE_DATA_WIDTH-1:0] status;
    logic force_timer_overflow;
    logic ss_frz;
    logic ss_stall;
    logic ss_wr;
    logic [31:0] ss_q_hi, ss_q_cd, ss_q_ch, ss_q_tm;

    always_comb ss_wr = ss_we && ss_frz;
    always_comb ss_frozen = ss_frz;

    reset_sync reset_sync (
        .clk,
        .arst_n(ic_n),
        .reset
    );

    host_if host_if (
        .opl2_reg_wr(host_reg_wr),
        .*
    );

    // M2: a state write of words 000-0FF is a register write
    always_comb begin
        opl2_reg_wr = host_reg_wr;
        if (ss_wr && !ss_a[8]) begin
            opl2_reg_wr.valid = 1;
            opl2_reg_wr.address = ss_a[7:0];
            opl2_reg_wr.data = ss_d[7:0];
        end
    end

    // pulse once per sample period
    clk_div #(
        .CLK_DIV_COUNT(CLK_DIV_COUNT),
        .SS_PHASE(CLK_DIV_COUNT/2)
    ) sample_clk_gen (
        .clk_en(sample_clk_en),
        .*
    );

    channels channels (
        .*
    );

    leds leds (
        .*
    );

    /*
     * If we don't need timers, don't instantiate to save area
     */
    generate
    if (INSTANTIATE_TIMERS)
        timers timers (
            .*
        );
    else
        always_comb begin
            irq_n = 1;
            ss_q_tm = 0;
        end
    endgenerate

    always_ff @(posedge clk)
        ss_q <= ss_q_hi | ss_q_cd | ss_q_ch | ss_q_tm;
endmodule
`default_nettype wire
