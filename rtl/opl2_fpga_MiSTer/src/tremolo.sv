// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: tremolo counters on the state port (PLAN 7.8 M2)
// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: tremolo rewritten to the reference timing (DEV_NOTES 2026-11-23)
/*******************************************************************************
#   +html+<pre>
#
#   FILENAME: tremolo.sv
#   AUTHOR: Greg Taylor     CREATION DATE: 2 Nov 2014
#
#   DESCRIPTION:
#
#   CHANGE HISTORY:
#   2 Nov 2014    Greg Taylor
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
/* altera message_off 10230 */

module tremolo
    import opl2_pkg::*;
(
    input wire clk,
    input wire sample_clk_en,
    input wire [OP_NUM_WIDTH-1:0] op_num,
    input wire dam, // depth of tremolo
    output logic [AM_VAL_WIDTH-1:0] am_val_p2 = 0,
    input wire ss_wr, // M2 state port: word 162 {first_sample, sample_cnt, tremolo_pos}
    input wire [8:0] ss_a,
    input wire [31:0] ss_d,
    output logic [31:0] ss_q_tr
);
    localparam TREMOLO_POSITIONS = 210;       // positions per cycle
    localparam TREMOLO_SAMPLES_PER_POS = 64;  // samples per position

    logic [$clog2(TREMOLO_SAMPLES_PER_POS)-1:0] sample_cnt = '1;
    logic [$clog2(TREMOLO_POSITIONS)-1:0] tremolo_pos = 0;
    logic [$clog2(TREMOLO_POSITIONS)-1:0] folded_p1;
    logic first_sample = 1;
    logic dam_p1 = 0;

    /*
     * Low-Frequency Oscillator (LFO)
     * 3.7 Hz: 210 positions of 64 samples, a triangle rising for 105 positions and falling for 105
     */
    always_ff @(posedge clk)
        if (sample_clk_en && op_num == 0) begin
            first_sample <= 0;
            sample_cnt <= sample_cnt + 1;
            if (sample_cnt == TREMOLO_SAMPLES_PER_POS - 1 && !first_sample)
                tremolo_pos <= tremolo_pos == TREMOLO_POSITIONS - 1 ? 0 : tremolo_pos + 1;
        end
        else if (ss_wr && ss_a == 9'h162)
            {first_sample, sample_cnt, tremolo_pos} <= ss_d[$clog2(TREMOLO_SAMPLES_PER_POS)+$clog2(TREMOLO_POSITIONS):0];

    always_comb ss_q_tr = ss_a == 9'h162 ? 32'({first_sample, sample_cnt, tremolo_pos}) : 32'd0;

    always_comb folded_p1 = tremolo_pos < TREMOLO_POSITIONS/2 ? tremolo_pos : TREMOLO_POSITIONS - tremolo_pos;

    always_ff @(posedge clk) begin
        dam_p1 <= dam;
        if (dam_p1)
            am_val_p2 <= folded_p1 >> 2;
        else
            am_val_p2 <= folded_p1 >> 4;
    end
endmodule
`default_nettype wire
