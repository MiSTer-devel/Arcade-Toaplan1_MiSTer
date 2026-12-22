// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: vibrato counter on the state port (PLAN 7.8 M2)
// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: vibrato rewritten to the chip rule (DEV_NOTES 2026-11-23)
/*******************************************************************************
#   +html+<pre>
#
#   FILENAME: vibrato.sv
#   AUTHOR: Greg Taylor     CREATION DATE: 13 Oct 2014
#
#   DESCRIPTION:
#   Prepare the phase increment for the NCO (calc multiplier and vibrato)
#
#   CHANGE HISTORY:
#   13 Oct 2014    Greg Taylor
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

module vibrato
    import opl2_pkg::*;
(
    input wire clk,
    input wire sample_clk_en,
    input wire [OP_NUM_WIDTH-1:0] op_num,
    input wire [REG_FNUM_WIDTH-1:0] fnum,
    input wire dvb,
    output logic signed [VIB_VAL_WIDTH:0] vib_val_p0,
    input wire ss_wr, // M2 state port: word 163 vibrato_index
    input wire [8:0] ss_a,
    input wire [31:0] ss_d,
    output logic [31:0] ss_q_pi
);
    localparam VIBRATO_INDEX_WIDTH = 13;

    logic [VIBRATO_INDEX_WIDTH-1:0] vibrato_index = '1;
    logic [VIBRATO_INDEX_WIDTH-1:0] vibrato_index_now;
    logic [2:0] vibpos;
    logic [VIB_VAL_WIDTH-1:0] range;

    /*
     * Low-Frequency Oscillator (LFO)
     * 6.07Hz (Sample Freq/2**13), eight positions of 1024 samples
     */
    always_ff @(posedge clk)
        if (sample_clk_en && op_num == 0)
            vibrato_index <= vibrato_index + 1;
        else if (ss_wr && ss_a == 9'h163)
            vibrato_index <= ss_d[VIBRATO_INDEX_WIDTH-1:0];

    always_comb ss_q_pi = ss_a == 9'h163 ? 32'(vibrato_index) : 32'd0;

    // operator 0 is evaluated in the cycle of its own pulse: give it the value the counter is about to take
    always_comb vibrato_index_now = (sample_clk_en && op_num == 0) ? vibrato_index + 1'b1 : vibrato_index;
    always_comb vibpos = vibrato_index_now[VIBRATO_INDEX_WIDTH-1 -: 3];

    always_comb begin
        range = fnum >> 7;
        if (vibpos[1:0] == 0)
            range = 0;
        else if (vibpos[0])
            range = range >> 1;
        if (!dvb)
            range = range >> 1;
        vib_val_p0 = vibpos[2] ? -$signed({1'b0, range}) : $signed({1'b0, range});
    end
endmodule
`default_nettype wire
