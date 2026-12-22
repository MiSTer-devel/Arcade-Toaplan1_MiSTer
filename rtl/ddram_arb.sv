// DDRAM arbiter for screen_rotate, the Rally Bike SCU and the save stream (PHASE7_SAVESTATE_DESIGN 3.4).
// Priority rotation > SCU > save stream; the grant is kept while a presented command waits on BUSY.
// Every client issues one-beat commands. No reset of the queues: they track commands already on the DDRAM bus.
module ddram_arb
(
    input  wire        clk,
    input  wire        reset,           // clears the overflow flag

    // screen_rotate (sys/arcade_video.v): write pulses that never wait, DIN = pixel twice, BE 0F or F0
    input  wire        rot_we,
    input  wire [28:0] rot_addr,
    input  wire [63:0] rot_din,
    input  wire  [7:0] rot_be,

    // Rally Bike SCU (rtl/scu_ddram.sv)
    input  wire        scu_rd,
    input  wire        scu_we,
    input  wire [28:0] scu_addr,
    input  wire [63:0] scu_din,
    input  wire  [7:0] scu_be,
    input  wire  [7:0] scu_burstcnt,
    output wire        scu_busy,
    output wire        scu_dout_ready,

    // save stream (memory_stream; 64-bit word address)
    input  wire        ss_rd,
    input  wire        ss_we,
    input  wire [28:0] ss_addr,
    input  wire [63:0] ss_din,
    input  wire  [7:0] ss_be,
    input  wire  [7:0] ss_burstcnt,
    output wire        ss_busy,
    output wire        ss_dout_ready,

    // DDRAM port
    input  wire        ddr_busy,
    input  wire        ddr_dout_ready,
    output wire  [7:0] ddr_burstcnt,
    output wire [28:0] ddr_addr,
    output wire [63:0] ddr_din,
    output wire  [7:0] ddr_be,
    output wire        ddr_we,
    output wire        ddr_rd,

    output wire        overflow         // sticky: a rotation write or a read owner was dropped
);

localparam [1:0] C_ROT = 2'd0, C_SCU = 2'd1, C_SS = 2'd2;

// rotation write hold: RAM (256) -> rq (RAM output) -> hq (presented); entry {address, pixel, upper half}
(* ramstyle = "M10K, no_rw_check" *) reg [61:0] fmem [0:255];
reg   [7:0] f_wp = 8'd0;
reg   [7:0] f_rp = 8'd0;
reg   [8:0] f_n  = 9'd0;
reg  [61:0] rq;
reg         rqv  = 1'b0;
reg  [61:0] hq;
reg         hv   = 1'b0;

wire [61:0] r_in    = { rot_addr, rot_din[31:0], rot_be[4] };
wire        f_empty = !hv && !rqv && f_n == 9'd0;
wire        byp     = rot_we && f_empty;                  // a lone write is presented in its own cycle
wire        rot_req = hv || byp;
wire [61:0] r_cmd   = hv ? hq : r_in;

// grant
reg         lock   = 1'b0;
reg   [1:0] lock_c = C_SCU;
wire        scu_req = scu_rd | scu_we;
wire        ss_req  = ss_rd | ss_we;
wire  [1:0] sel     = lock    ? lock_c :
                      rot_req ? C_ROT  :
                      scu_req ? C_SCU  :
                      ss_req  ? C_SS   : C_SCU;
wire        sel_rot = sel == C_ROT;
wire        sel_ss  = sel == C_SS;
wire        sel_scu = !sel_rot && !sel_ss;

assign ddr_we       = sel_rot ? rot_req                         : sel_ss ? ss_we       : scu_we;
assign ddr_rd       = sel_rot ? 1'b0                            : sel_ss ? ss_rd       : scu_rd;
assign ddr_addr     = sel_rot ? r_cmd[61:33]                    : sel_ss ? ss_addr     : scu_addr;
assign ddr_din      = sel_rot ? { r_cmd[32:1], r_cmd[32:1] }    : sel_ss ? ss_din      : scu_din;
assign ddr_be       = sel_rot ? ( r_cmd[0] ? 8'hF0 : 8'h0F )    : sel_ss ? ss_be       : scu_be;
assign ddr_burstcnt = sel_rot ? 8'd1                            : sel_ss ? ss_burstcnt : scu_burstcnt;

// SCU as before (BUSY alone while it holds the grant); the stream sees busy only with a command presented
assign scu_busy = ddr_busy | !sel_scu;
assign ss_busy  = ss_req & ( ddr_busy | !sel_ss );

always @(posedge clk) begin
    lock   <= ( ddr_rd | ddr_we ) & ddr_busy;
    lock_c <= sel;
end

// rotation FIFO
wire rot_acc = sel_rot && rot_req && !ddr_busy;
wire h_pop   = hv && rot_acc;
wire h_free  = !hv || h_pop;
wire byp_keep = byp && !rot_acc;                          // not taken: held in hq, presented unchanged
wire rq_mv   = rqv && h_free;
wire f_rd    = f_n != 9'd0 && ( !rqv || rq_mv );
wire f_full  = f_n[8];
wire f_push  = rot_we && !f_empty;                        // behind older writes
wire f_wr    = f_push && !f_full;

always @(posedge clk) begin
    if (f_wr) fmem[f_wp] <= r_in;
    if (f_rd) rq <= fmem[f_rp];
end

always @(posedge clk) begin
    if (f_wr) f_wp <= f_wp + 8'd1;
    if (f_rd) f_rp <= f_rp + 8'd1;
    f_n <= f_n + { 8'd0, f_wr } - { 8'd0, f_rd };
    if (f_rd)       rqv <= 1'b1;
    else if (rq_mv) rqv <= 1'b0;
    if (byp_keep) begin
        hq <= r_in; hv <= 1'b1;
    end else if (rq_mv) begin
        hq <= rq; hv <= 1'b1;
    end else if (h_pop) begin
        hv <= 1'b0;
    end
end

// read owners in issue order (1 = save stream); data returns in order
reg  [31:0] own  = 32'd0;
reg   [4:0] o_wp = 5'd0;
reg   [4:0] o_rp = 5'd0;
reg   [5:0] o_n  = 6'd0;
wire        rd_acc  = ddr_rd && !ddr_busy;
wire        o_ss    = o_n != 6'd0 && own[o_rp];
wire        o_pop   = ddr_dout_ready && o_n != 6'd0;
wire        o_full  = o_n[5];
wire        o_push  = rd_acc && ( !o_full || o_pop );

assign ss_dout_ready  = ddr_dout_ready &  o_ss;
assign scu_dout_ready = ddr_dout_ready & !o_ss;

always @(posedge clk) begin
    if (o_push) begin
        own[o_wp] <= sel_ss;
        o_wp <= o_wp + 5'd1;
    end
    if (o_pop) o_rp <= o_rp + 5'd1;
    o_n <= o_n + { 5'd0, o_push } - { 5'd0, o_pop };
end

reg ovf = 1'b0;
assign overflow = ovf;
always @(posedge clk) begin
    if (reset)                                         ovf <= 1'b0;
    else if (( f_push && f_full ) || ( rd_acc && !o_push )) ovf <= 1'b1;
end

endmodule
