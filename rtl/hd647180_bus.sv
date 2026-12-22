// hd647180_bus.sv : the HD647180X wait-state generator and refresh controller around the T80 in HD64180 states (boards 5/6).
// Hitachi U94 HD647180X manual: section 4 (DCNTL; table 4-2: memory MWI, external I/O IWI+1, on-chip I/O 0, INT0 acknowledge
// 2/4/5/6 waits; reset MWI = IWI = 11), section 9 (RCR; a refresh cycle every 10/20/40/80 states, 2 or 3 states long; reset
// REFE = REFW = 1, CYC = 00) and table E-1 (a refresh starts at the end of a machine cycle, not in a wait state or a refresh).
// DCNTL and RCR are shadowed from writes to on-chip 0032 and 0036 (A15-A8 = 0, ICR IOA7 = 0). Waits go through WAIT_n, which
// the T80 samples in T2 as the chip samples WAIT; a refresh cycle holds the T80's CEN_p after a machine cycle (T80 Z_MCE).
// PHASE7_HD64180_TIMING.md section 13.
module hd647180_bus (
    input  wire        clk,
    input  wire        en,          // boards 5/6
    input  wire        rst,         // the MCU's reset (not the save state's Z80 hold)
    input  wire        cen_p,       // phi state enable (clk_3_5M)
    input  wire        m1_n,
    input  wire        mreq_n,
    input  wire        iorq_n,
    input  wire        wr_n,
    input  wire [15:0] a,
    input  wire  [7:0] dout,
    input  wire        mce,         // T80 Z_MCE: the current state ends a machine cycle
    output wire        cen_t80,     // T80 CEN_p: cen_p, held through a refresh cycle
    output wire        wait_n,      // memory, I/O and INT0 acknowledge waits
    output wire [15:0] st,          // save state: MWI, IWI, REFE, REFW, CYC, refresh pending, refresh timer
    input  wire        st_we,       // restore
    input  wire [15:0] st_d
);

reg  [1:0] mwi = 2'd3, iwi = 2'd3;      // DCNTL bits 7-6, 5-4
reg        refe = 1'b1, refw = 1'b1;    // RCR bits 7, 6
reg  [1:0] cyc = 2'd0;                  // RCR bits 1-0
reg  [6:0] tmr = 7'd0;                  // refresh interval timer, phi states
reg        pend = 1'b0;                 // refresh requested
reg  [1:0] hold = 2'd0;                 // refresh states still to come
reg  [2:0] wcnt = 3'd0;                 // wait states still to come
reg        wreg = 1'b1;
reg        cp_l = 1'b0, sup_q = 1'b0, mreq_l = 1'b1, iorq_l = 1'b1, m1_l = 1'b1;

wire       step  = cen_p && !cp_l;                              // one phi state
wire [6:0] ival  = 7'd10 << cyc;                                // 10, 20, 40, 80 states
wire       start = en && pend && mce && hold == 2'd0;           // a refresh cycle after this machine cycle
wire       sup   = step ? ( start || hold != 2'd0 ) : sup_q;    // T80 held (cen_p may stay high in a pause)
wire       tstep = step && !( en && ( start || hold != 2'd0 ) );   // a T80 state
wire       ext   = a[15:7] != 9'd0;                             // off chip (on-chip I/O is 0000-007F)
wire [2:0] ackw  = ( iwi == 2'd0 ) ? 3'd0 : { 1'b0, iwi } + 3'd1;  // INT0 acknowledge waits beyond the T80's 2: 0, 2, 3, 4
wire [6:0] sti   = 7'd10 << st_d[9:8];
wire [6:0] stt   = ( st_d[6:0] >= 7'd2 ) ? st_d[6:0] - 7'd2 : st_d[6:0] + sti - 7'd2;   // before the restore's two T80 steps

assign cen_t80 = cen_p && !( en && sup );
assign wait_n  = !en || wreg;
assign st      = en ? { mwi, iwi, refe, refw, cyc, pend, tmr } : 16'd0;

always @(posedge clk) begin
    cp_l <= cen_p;
    if ( step ) sup_q <= start || hold != 2'd0;
    if ( tstep ) begin mreq_l <= mreq_n; iorq_l <= iorq_n; m1_l <= m1_n; end   // strobes before this T80 state
    if ( rst ) begin
        mwi <= 2'd3; iwi <= 2'd3; refe <= 1'b1; refw <= 1'b1; cyc <= 2'd0;
        tmr <= 7'd0; pend <= 1'b0; hold <= 2'd0; wcnt <= 3'd0; wreg <= 1'b1;
    end else if ( st_we ) begin
        { mwi, iwi, refe, refw, cyc, pend } <= st_d[15:7]; tmr <= stt; hold <= 2'd0; wcnt <= 3'd0; wreg <= 1'b1;
    end else begin
        if ( !iorq_n && !wr_n && a == 16'h0032 ) { mwi, iwi } <= dout[7:4];
        if ( !iorq_n && !wr_n && a == 16'h0036 ) { refe, refw, cyc } <= { dout[7:6], dout[1:0] };
        if ( !refe ) begin
            tmr <= 7'd0; pend <= 1'b0;   // refresh controller disabled
        end else if ( step ) begin
            tmr <= ( tmr >= ival - 7'd1 ) ? 7'd0 : tmr + 7'd1;
            pend <= ( pend && !start ) || tmr >= ival - 7'd1;
        end
        if ( step ) begin
            if ( start ) hold <= refw ? 2'd2 : 2'd1;   // 3 or 2 states with this one
            else if ( hold != 2'd0 ) hold <= hold - 2'd1;
        end
        if ( tstep ) begin   // at T1 to T2: the first state that samples WAIT
            if ( !mreq_n && mreq_l ) begin wcnt <= { 1'b0, mwi }; wreg <= mwi == 2'd0; end
            else if ( !iorq_n && iorq_l && m1_n && ext ) begin wcnt <= { 1'b0, iwi }; wreg <= iwi == 2'd0; end   // the T80 adds one
            else if ( !m1_n && m1_l && mreq_n ) begin wcnt <= ackw; wreg <= ackw == 3'd0; end
            else if ( wcnt != 3'd0 ) begin wcnt <= wcnt - 3'd1; wreg <= wcnt == 3'd1; end
        end
    end
end

endmodule
