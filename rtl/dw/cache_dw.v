///----------------------------------------------------------------------------
//
//  Copyright 2022 Darren Olafson
//
//  MiSTer Copyright (C) 2017 Sorgelig
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//----------------------------------------------------------------------------

// Direct-mapped read-only cache for the 68000 program ROM. The RAM's port-B
// address is registered, so a tag match cannot be acknowledged in the same
// cycle that a new CPU address is presented. Latch the request, wait for the
// corresponding RAM word, then hold the response until AS releases the cycle.
module cache_dw
(
    input reset,
    input clk,

    input         cache_req,
    input  [22:0] cache_addr,

    output reg        cache_valid,
    output     [15:0] cache_data,

    input  [15:0] rom_data,
    input         rom_valid,

    output reg        rom_req,
    output reg [22:0] rom_addr
);

localparam [2:0] IDLE     = 3'd0;
localparam [2:0] TAG_WAIT = 3'd1;
localparam [2:0] LOOKUP   = 3'd2;
localparam [2:0] MISS     = 3'd3;
localparam [2:0] RESPONSE = 3'd4;

reg [22:10] tag [1023:0];
reg [1023:0] valid;
reg [2:0] state = IDLE;
reg [22:0] request_addr;
reg [15:0] response_data;

wire [9:0] request_index = request_addr[9:0];
wire       request_hit = valid[request_index] &&
                         (tag[request_index] == request_addr[22:10]);
wire       fill_write = (state == MISS) && rom_valid;
wire [15:0] cache_ram_data;

assign cache_data = response_data;

always @(posedge clk) begin
    if (reset) begin
        state <= IDLE;
        valid <= 1024'd0;
        cache_valid <= 1'b0;
        rom_req <= 1'b0;
        rom_addr <= 23'd0;
        request_addr <= 23'd0;
        response_data <= 16'd0;
    end else begin
        case (state)
            IDLE: begin
                cache_valid <= 1'b0;
                rom_req <= 1'b0;
                if (cache_req) begin
                    request_addr <= cache_addr;
                    state <= TAG_WAIT;
                end
            end

            TAG_WAIT: begin
                cache_valid <= 1'b0;
                rom_req <= 1'b0;

                if (!cache_req) begin
                    state <= IDLE;
                end else if (cache_addr != request_addr) begin
                    request_addr <= cache_addr;
                end else begin
                    // Quartus implements the tag array with a registered read
                    // address. Give both tag and data RAMs a complete lookup
                    // clock before deciding whether the request hit.
                    state <= LOOKUP;
                end
            end

            LOOKUP: begin
                cache_valid <= 1'b0;
                rom_req <= 1'b0;

                if (!cache_req) begin
                    state <= IDLE;
                end else if (cache_addr != request_addr) begin
                    // Be robust to a back-to-back bus cycle with no idle clock.
                    request_addr <= cache_addr;
                    state <= TAG_WAIT;
                end else if (request_hit) begin
                    response_data <= cache_ram_data;
                    cache_valid <= 1'b1;
                    state <= RESPONSE;
                end else begin
                    rom_addr <= request_addr;
                    rom_req <= 1'b1;
                    state <= MISS;
                end
            end

            MISS: begin
                // Keep the controller request asserted until its paired data
                // response arrives. The 68000 holds its address while DTACK is
                // inactive, so an in-flight miss cannot change addresses.
                rom_req <= 1'b1;
                cache_valid <= 1'b0;

                if (rom_valid) begin
                    tag[request_index] <= request_addr[22:10];
                    valid[request_index] <= 1'b1;
                    response_data <= rom_data;
                    rom_req <= 1'b0;
                    cache_valid <= 1'b1;
                    state <= RESPONSE;
                end
            end

            default: begin // RESPONSE
                rom_req <= 1'b0;
                if (!cache_req) begin
                    cache_valid <= 1'b0;
                    state <= IDLE;
                end else if (cache_addr != request_addr) begin
                    cache_valid <= 1'b0;
                    request_addr <= cache_addr;
                    state <= TAG_WAIT;
                end else begin
                    cache_valid <= 1'b1;
                end
            end
        endcase
    end
end

dual_port_ram #(.LEN(1024), .DATA_WIDTH(16)) cache_ram (
    .clock_a  (clk),
    .address_a(request_index),
    .wren_a   (fill_write),
    .data_a   (rom_data),
    .q_a      (),

    .clock_b  (clk),
    .address_b(cache_addr[9:0]),
    .data_b   (16'd0),
    .wren_b   (1'b0),
    .q_b      (cache_ram_data)
);

endmodule
