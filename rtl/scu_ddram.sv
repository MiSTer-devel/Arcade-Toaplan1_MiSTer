// Rally Bike SCU sprite ROM in DDRAM: download loader, one-line-ahead prefetcher and line buffer for the SCU.
// From the PLAN 0.11 spike; instanced by rtl/scu.sv; 32-slot list per line (SPRITE_ENGINE_SPEC 2).
module scu_ddram #(parameter [28:0] BASE = 29'h06000000)  // 64-bit word address of byte 0x30000000
(
    input             clk,
    input             rst_ld,    // hardware reset only: the loader runs while the core is held in reset for the download
    input             reset,     // core reset: prefetch scan

    // ROM download (index 0, SCU region of the MRA image)
    input             ioctl_download,
    input             ioctl_wr,
    input      [26:0] ioctl_addr,
    input       [7:0] ioctl_dout,
    input      [15:0] ioctl_index,
    output            ioctl_wait,

    // prefetch request: fill bank pf_line[0] for render line pf_line
    input             pf_start,
    input       [9:0] pf_line,

    // listed: sprites below n_cut, rows below r_cut of n_cut; the records' {code, row}
    input       [9:0] n_cut,
    input       [4:0] r_cut,
    input      [14:0] rec_p,
    input      [14:0] rec_c,

    // copy of the sprite attribute buffer
    output reg [10:0] attr_addr,
    input      [15:0] attr_dout,

    // line buffer read port for the SCU: {bank, slot} (slots 0-31, records 32 and 33)
    input       [6:0] lb_raddr,
    output     [63:0] lb_q,

    // slot attributes at {bank, slot}; entries listed per bank
    input       [5:0] sa_raddr,
    output     [32:0] sa_q,
    output reg  [9:0] pf_n0,
    output reg  [9:0] pf_n1,

    // DDRAM master
    output reg        m_rd,
    output reg        m_we,
    output reg [28:0] m_addr,
    output reg [63:0] m_din,
    output reg  [7:0] m_be,
    output      [7:0] m_burstcnt,
    input             m_busy,
    input      [63:0] m_dout,
    input             m_dout_ready,

    // lost download bytes; prefetch restarted before done
    output reg [15:0] err_ld,
    output reg [15:0] err_pf
);

assign m_burstcnt = 8'd1;

// loader: the SCU region 0x180000-0x1BFFFF is 0x40000-aligned, so offset = ioctl_addr[17:0]:
// plane p = offset[17:16], SCU address a = offset[15:0], DDRAM word a[15:1], byte lane {a[0], p}
wire        ld_hit = ioctl_download && ioctl_wr && ioctl_index == 16'd0 && ioctl_addr >= 27'h0180000 && ioctl_addr < 27'h01C0000;
reg         ld_pend;
reg  [28:0] ld_addr;
reg   [7:0] ld_be;
reg   [7:0] ld_byte;
assign ioctl_wait = ld_pend;

// prefetcher state
localparam [1:0] PF_IDLE = 2'd0, PF_SCAN = 2'd1, PF_DRAIN = 2'd2, PF_REC = 2'd3;
reg   [1:0] pf_state;
reg   [9:0] pf_y;
reg         pf_bank;
reg  [11:0] scan_i;          // attribute word addressed now, 0..2047 (equals attr_addr)
reg  [11:0] scan_i_d1;       // word whose data is on attr_dout this cycle
reg         scan_v_d1;
reg  [10:0] w0_idx;
reg  [15:0] w1, w2;
reg   [9:0] ord;             // entries listed on this line; slot = ord[4:0]
reg   [1:0] rec_n;           // record fetches queued

// fetch queue (scan order) and slots of reads in flight
reg  [34:0] fq [15:0];       // {slot, DDRAM word address}
reg   [3:0] fq_wp, fq_rp;
reg   [4:0] fq_n;
reg   [5:0] oq [15:0];
reg   [3:0] oq_wp, oq_rp;
reg   [4:0] oq_n;

// visibility on word 3, with the SCU's own expressions (Arcade-RallyBike.sv states 7 to 9)
wire  [9:0] pos_y = { 1'b0, attr_dout[15:7] } - 10'd16;
wire        vis   = attr_dout[15:7] != 9'h100 && ( $signed(pf_y) >= $signed(pos_y) ) && $signed(pf_y) < ( $signed(pos_y) + 10'sd16 );
wire  [9:0] spr_y = pf_y - pos_y;
wire  [3:0] row   = w1[9] ? ~spr_y[3:0] : spr_y[3:0];
// listed by the vblank build: below n_cut, or the first r_cut rows of n_cut (2.1)
wire  [9:0] spr_n = { 1'b0, scan_i_d1[10:2] };
wire        lst   = spr_n < n_cut || ( spr_n == n_cut && { 1'b0, spr_y[3:0] } < r_cut );

wire accepted = ( m_rd || m_we ) && !m_busy;
wire fq_full  = fq_n >= 5'd14;
wire fq_push_s = scan_v_d1 && scan_i_d1[1:0] == 2'd3 && vis && lst;
wire fq_push_r = pf_state == PF_REC && !scan_v_d1 && rec_n != 2'd2 && !fq_full;
wire fq_push  = fq_push_s || fq_push_r;
wire fq_pop   = m_rd && !m_busy;
wire [4:0] fq_left = fq_n - ( fq_pop ? 5'd1 : 5'd0 );
wire [3:0] fq_head = fq_rp + ( fq_pop ? 4'd1 : 4'd0 );
wire [34:0] fq_in = fq_push_s ? { 1'b0, ord[4:0], BASE + { 14'd0, w0_idx, row } } :
                    rec_n == 2'd0 ? { 6'd32, BASE + { 14'd0, rec_p } } : { 6'd33, BASE + { 14'd0, rec_c } };

// loader, DDRAM commands and queues
always @(posedge clk) begin
    if (rst_ld) begin
        ld_pend <= 1'b0;
        m_we <= 1'b0;
        m_rd <= 1'b0;
        fq_wp <= 4'd0; fq_rp <= 4'd0; fq_n <= 5'd0;
        oq_wp <= 4'd0; oq_rp <= 4'd0; oq_n <= 5'd0;
        err_ld <= 16'd0;
    end else begin
        // loader: one write pending at a time, ioctl_wait held until DDRAM accepts it
        if (ld_hit) begin
            if (ld_pend) err_ld <= err_ld + 16'd1;
            ld_pend <= 1'b1;
            ld_addr <= BASE + { 14'd0, ioctl_addr[15:1] };
            ld_be   <= 8'd1 << { ioctl_addr[0], ioctl_addr[17:16] };
            ld_byte <= ioctl_dout;
        end else if (m_we && !m_busy) begin
            ld_pend <= 1'b0;
        end

        // next DDRAM command once the current one is accepted or none is presented
        if (!( m_rd || m_we ) || accepted) begin
            if (ld_pend && !( m_we && accepted )) begin
                m_we <= 1'b1; m_rd <= 1'b0;
                m_addr <= ld_addr; m_be <= ld_be; m_din <= {8{ld_byte}};
            end else if (fq_left != 5'd0 && oq_n < 5'd14) begin
                m_we <= 1'b0; m_rd <= 1'b1;
                m_addr <= fq[fq_head][28:0];
            end else begin
                m_we <= 1'b0; m_rd <= 1'b0;
            end
        end

        // queues: an accepted read moves its slot to the in-flight queue; returning data retires it
        if (fq_pop) begin
            oq[oq_wp] <= fq[fq_rp][34:29];
            oq_wp <= oq_wp + 4'd1;
            fq_rp <= fq_rp + 4'd1;
        end
        if (fq_push) begin
            fq[fq_wp] <= fq_in;
            fq_wp <= fq_wp + 4'd1;
        end
        fq_n <= fq_n + ( fq_push ? 5'd1 : 5'd0 ) - ( fq_pop ? 5'd1 : 5'd0 );
        if (m_dout_ready) oq_rp <= oq_rp + 4'd1;
        oq_n <= oq_n + ( fq_pop ? 5'd1 : 5'd0 ) - ( m_dout_ready ? 5'd1 : 5'd0 );
    end
end

// prefetch scan
always @(posedge clk) begin
    if (reset) begin
        pf_state <= PF_IDLE;
        scan_v_d1 <= 1'b0;
        err_pf <= 16'd0;
        pf_n0 <= 10'd0;
        pf_n1 <= 10'd0;
    end else begin
        // scan: attr_addr = scan_i is registered in the RAM at this edge, its data appears next cycle (d1)
        scan_v_d1 <= pf_state == PF_SCAN && !pf_start && !fq_full;
        scan_i_d1 <= scan_i;
        if (scan_v_d1) begin
            if (scan_i_d1[1:0] == 2'd0) w0_idx <= attr_dout[10:0];
            if (scan_i_d1[1:0] == 2'd1) w1 <= attr_dout;
            if (scan_i_d1[1:0] == 2'd2) w2 <= attr_dout;
            if (fq_push_s) ord <= ord + 10'd1;
        end

        if (pf_start) begin
            if (pf_state != PF_IDLE) err_pf <= err_pf + 16'd1;
            pf_state <= PF_SCAN;
            pf_y <= pf_line;
            pf_bank <= pf_line[0];
            scan_i <= 12'd0;
            attr_addr <= 11'd0;
            ord <= 10'd0;
            rec_n <= 2'd0;
        end else if (pf_state == PF_SCAN) begin
            if (!fq_full) begin
                if (scan_i == 12'd2047) begin
                    pf_state <= PF_REC;
                end else begin
                    scan_i <= scan_i + 12'd1;
                    attr_addr <= scan_i[10:0] + 11'd1;
                end
            end
        end else if (pf_state == PF_REC) begin
            // after the last word: the two clear records, then this bank's count
            if (fq_push_r) rec_n <= rec_n + 2'd1;
            if (!scan_v_d1 && rec_n == 2'd2) begin
                if (pf_bank) pf_n1 <= ord; else pf_n0 <= ord;
                pf_state <= PF_DRAIN;
            end
        end else if (pf_state == PF_DRAIN) begin
            if (!scan_v_d1 && fq_n == 5'd0 && oq_n == 5'd0 && !m_rd) pf_state <= PF_IDLE;
        end
    end
end

// slot attributes, written as each entry is queued
dual_port_ram #(.LEN(64), .DATA_WIDTH(33)) slot_attr
(
    .clock_a( clk ),
    .address_a( { pf_bank, ord[4:0] } ),
    .wren_a( fq_push_s ),
    .data_a( { w0_idx, row, w1[5:0], w1[8], w1[11:10], w2[15:7] } ),
    .q_a( ),

    .clock_b( clk ),
    .address_b( sa_raddr ),
    .wren_b( 1'b0 ),
    .data_b( 33'd0 ),
    .q_b( sa_q )
);

// line buffer: bank = render line parity, entry = slot; port A written as reads return
dual_port_ram #(.LEN(128), .DATA_WIDTH(64)) line_buf
(
    .clock_a( clk ),
    .address_a( { pf_bank, oq[oq_rp] } ),
    .wren_a( m_dout_ready ),
    .data_a( m_dout ),
    .q_a( ),

    .clock_b( clk ),
    .address_b( lb_raddr ),
    .wren_b( 1'b0 ),
    .data_b( 64'd0 ),
    .q_b( lb_q )
);

endmodule
