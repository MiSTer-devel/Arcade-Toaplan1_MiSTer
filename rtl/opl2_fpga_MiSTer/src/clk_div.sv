// opl2_fpga_MiSTer 063fcb9 + Toaplan1 patch: halt at a fixed idle phase for the state port (PLAN 7.8 M2)
// Toaplan1 Phase 8 boot alignment: counter held at 0 while boot_rst is high
/*******************************************************************************
#   +html+<pre>
#
#   FILENAME: clk_div.sv
#   AUTHOR: Greg Taylor     CREATION DATE: 13 Oct 2014
#
#   DESCRIPTION:
#   Generates a clk enable pulse based on the frequency specified by
#   OUTPUT_CLK_EN_FREQ.
#
#   CHANGE HISTORY:
#   13 Oct 2014        Greg Taylor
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

module clk_div #(
    parameter CLK_DIV_COUNT = 0,
    parameter SS_PHASE = 0 // M2: counter value a halt waits for (operator and channel pipelines idle)
)(
    input wire clk,
    input wire boot_rst, // Phase 8: core reset, counter held at 0
    input wire ss_halt, // M2: halt request
    input wire [8:0] ss_a,
    output logic clk_en = 0,
    output logic ss_frz = 0, // M2: halted
    output logic ss_stall, // M2: halted this clock (timers too)
    output logic [31:0] ss_q_cd
);
    logic [$clog2(CLK_DIV_COUNT)-1:0] counter = 0;

    always_comb ss_stall = ss_halt && (ss_frz || counter == SS_PHASE);

    always_ff @(posedge clk)
        ss_frz <= ss_stall;

    always_ff @(posedge clk)
        if (boot_rst)
            counter <= 0;
        else if (!ss_stall) begin
            if (counter == CLK_DIV_COUNT - 1)
                counter <= 0;
            else
                counter <= counter + 1;
        end

    always_comb ss_q_cd = ss_a == 9'h169 ? 32'(counter) : 32'd0; // read only: SS_PHASE when halted

    always_ff @(posedge clk)
        clk_en <= (counter == CLK_DIV_COUNT - 1);

endmodule
`default_nettype wire
