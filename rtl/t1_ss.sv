// t1_ss: Phase 7.1 save states (PHASE7_SAVESTATE_DESIGN 2.7, 3.1-3.5): sequencer, chunk slaves, memory_stream.
// Save (step 5), restore validation by a dry run of memory_stream's read pass (step 6), restore apply (step 7).
// 68000 method after TaitoF2 9438df98 rtl/F2.sv 170-385 (level-7 handler, SSP record, reset into the handler); the rest core-side.
// Every hold or freeze lasts D = T + Kw - A0 clk_sys (A0 level-7 IACK, T 68000 release), so the machine resumes time-shifted by D.
// A restore resets the 68000 through the handler head to the save's hold point, then releases it as the save did.
// PLAN 7.8 M3: the board 8 DSP freezes with the interrupt logic; chunk 12 is its state (IKA32010 state port).

module t1_ss #(
    parameter [15:0] K_N = 16'd0,       // clk_sys of 68000 run time outside [A0, T] in a save: boards 0-7 at 10 MHz
    parameter [15:0] K_T = 16'd0,       // boards 0-7 at 17.5 MHz
    parameter [15:0] K_8 = 16'd0,       // board 8
    parameter [3:0]  C_E = 4'd0,        // save: E-counter steps, exception start to A0 plus T to the exit, mod 10
    parameter [3:0]  N_R = 4'd0         // restore: E-counter steps from the 68000 reset to its hold at the SSP write, mod 10
)
(
    input  wire         clk,
    input  wire         reset,
    input  wire   [3:0] pcb,
    input  wire         dw8,
    input  wire         turbo,
    input  wire         pause_cpu,

    input  wire         save_req,
    input  wire         load_req,
    input  wire   [1:0] req_slot,           // slot of either request

    // 68000 bus
    input  wire         cpu_as_n,
    input  wire         cpu_rw,
    input  wire         cpu_uds_n,
    input  wire         cpu_lds_n,
    input  wire   [2:0] cpu_fc,
    input  wire  [23:1] cpu_a,
    input  wire  [15:0] cpu_dout,
    input  wire         en2,                // 68000 enPhi2 (E-counter mirror)

    input  wire         int_en,             // the board's vblank interrupt enable
    input  wire         ipl_idle,           // ipl2_n & ipl1_n: no interrupt requested
    output reg          ipl7 = 1'b0,        // level 7 at the IPL inputs
    output wire         serve,              // vector, handler or stack word in place of the bus data
    output wire  [15:0] serve_data,
    output reg          hold68 = 1'b0,      // 68000 hold: clk10_count at 0 (boards 0-7), fx68_cpu_enable (board 8)
    output wire         irq_frz,            // interrupt logic frozen
    output reg          rst68 = 1'b0,       // restore: 68000 extReset and pwrUp
    output reg          as_mask = 1'b0,     // restore: 68000 AS masked to the board
    output reg          phi_flip = 1'b0,    // restore: fx68_phi1 toggled once (in reset, to the saved phase)
    output wire         dwait,              // DTACK held off: E-counter wait states
    output reg          sdsync = 1'b0,      // SDRAM refresh counter held, ROM controller and caches reset (32 clk)

    // raster and enable counters
    input  wire         vbl,
    input  wire   [8:0] vc,
    input  wire   [8:0] hc,
    input  wire   [3:0] pix,                // clk7_count / dw_clk7_count
    input  wire   [2:0] dw_acc,             // dw_cpu_cen_acc
    input  wire   [2:0] c10,                // clk10_count
    input  wire         phi1,               // fx68_phi1
    input  wire         phase8,             // fx68_phase

    // Z80
    input  wire         z_rst_n,            // T80 RESET_n
    input  wire         z_cen,              // clk_3_5M / dw_clk_3_5M
    input  wire   [4:0] z_cnt,              // clk_3_5_count / dw_clk_3_5_count
    input  wire         z_m1_n,
    input  wire         z_mreq_n,
    input  wire         z_halt_n,
    input  wire   [7:0] z_din,
    input  wire [211:0] z_reg,
    input  wire  [15:0] z_hd,               // HD647180X waits and refresh state (chunk 2 word 14; 0 on other boards)
    input  wire         z_park_en,          // 1 (the testbench forces 0 for the park timeout)
    output reg          zhold = 1'b0,       // Z80 hold: its enable counter stops at 2
    output reg          zrst = 1'b0,        // restore: Z80 reset
    output reg          dirset = 1'b0,      // restore: T80 DIRSet
    output reg  [211:0] dir = 212'd0,       // restore: T80 DIR (chunk 2)
    output reg   [15:0] zhd = 16'd0,        // restore: HD647180X state (chunk 2 word 14)
    output reg          zhd_we = 1'b0,

    // board 8 DSP
    input  wire         dsp_start,
    input  wire         dsp_rom_loaded,
    input  wire         dsp_halt,           // cpu_halt_by_dsp
    input  wire         dsp_men_n,
    input  wire  [11:0] dsp_pc,
    output wire         dsp_frz,            // DSP clock held, its state port live: with the interrupt logic (save A0 to D, restore)
    output wire         dsp_ss_en,          // chunk 12 element at dsp_ss_a read (save) or written (restore)
    output wire         dsp_ss_we,
    output wire   [8:0] dsp_ss_a,           // IKA32010 port word: elements 0-143 data RAM, 144-164 words 100-114
    output wire  [15:0] dsp_ss_d,
    input  wire  [15:0] q_dsp,              // port read data (registered in the module)

    output reg          opl_halt = 1'b0,    // OPL2 halted (M2): save from the park, restore from the apply, to the release
    input  wire         opl_frozen,         // OPL2 halted, its state port live (chunk 3)

    input  wire         hs_busy,            // high scores: a work-RAM port-B burst (rtl/hiscore.sv)
    input  wire  [17:0] hs_st,              // high-score state for the slot
    output reg          hs_ld = 1'b0,       // restore: hs_v into the high-score module (pulse)
    output reg   [17:0] hs_v = 18'd0,
    output wire         dsp_busy_o,         // board 8: DSP in a command

    input  wire [383:0] regs,               // chunk 1: 24 words of board registers
    output wire         rg_we,              // restore: chunk 1 word rg_a = rg_d
    output wire   [4:0] rg_a,
    output wire  [15:0] rg_d,

    // RAM port A takeover and read data (one clock after ram_a); restore writes
    output reg          ram_own = 1'b0,
    output wire  [15:0] ram_a,
    output wire  [10:3] ram_we,             // chunk writes: 3 OPL2 state, 5-10 RAMs (work RAM through wb_we)
    output wire  [63:0] ram_d,
    input  wire  [15:0] q_work,
    input  wire   [7:0] q_shared,
    input  wire  [31:0] q_tile,
    input  wire  [63:0] q_spr,
    input  wire  [15:0] q_size,
    input  wire  [31:0] q_pal,
    input  wire  [15:0] q_scu,
    input  wire  [31:0] q_opl,

    // stack write-back: work RAM port B reads each word the push overwrites; port A writes them back
    input  wire         ram_cs,             // work RAM select (68000 bus)
    input  wire  [15:0] q_work_b,           // work RAM port B read data
    output wire         wb_snoop,           // port B address = cpu_a[14:1] this clock
    output wire         wb_we,              // port A write of wb_d at ram_a (while ram_own)
    output wire  [15:0] wb_d,

    // DDRAM stream port (rtl/ddram_arb.sv)
    output wire         ddr_rd,
    output wire         ddr_we,
    output wire  [28:0] ddr_addr,
    output wire  [63:0] ddr_din,
    output wire   [7:0] ddr_be,
    output wire   [7:0] ddr_burstcnt,
    input  wire         ddr_busy,
    input  wire         ddr_dout_ready,
    input  wire  [63:0] ddr_dout,

    output reg    [3:0] st = 4'd0,          // sequencer state
    output reg    [2:0] res = 3'd0,         // last save: 1 written, 2-6 timeout (safe point, IACK, park, stream, raster)
    output reg    [7:0] nsave = 8'd0,       // save sequences ended
    output reg          invalid = 1'b0,     // a load found the slot invalid (info 14)
    output wire         busy,               // a save or load is pending or running: a new request is refused
    output reg          save_fail = 1'b0,   // a save ended without writing the slot (res 2-5)
    output reg          save_ok = 1'b0,     // a save ended with the slot written (res 1 or 6): savestate_ui's autoincrement
    output reg          cancel = 1'b0,      // a reset ended a pending or running save or load
    output reg          rate_bad = 1'b0,    // a load's release point lies past this refresh rate's frame (a Native save in NTSC)
    output reg          apply_fail = 1'b0   // a restore failed after writing the machine: held until the core resets
);

localparam [3:0] ST_IDLE = 4'd0, ST_SAFE = 4'd1, ST_IACK = 4'd2, ST_HEAD = 4'd3, ST_PARK = 4'd4, ST_STREAM = 4'd5,
                 ST_HOLD = 4'd6, ST_EXIT = 4'd7, ST_WB = 4'd8,
                 ST_RFRZ = 4'd9, ST_RSTR = 4'd10, ST_R68 = 4'd11, ST_RWAIT = 4'd12, ST_TQ = 4'd13, ST_FAIL = 4'd14;

// level-7 handler at $FF0000, TaitoF2 9438df98 rtl/F2.sv 192-210 (push, SSP to $FF0000; tail pops and rte); a restore enters at $FF0008
localparam [255:0] HANDLER = { 16'h0000, 16'h0000, 16'h0000, 16'h4e73, 16'h7fff, 16'h4cdf, 16'h4e66, 16'h2c5f,
                               16'h2c8f, 16'h0000, 16'h00ff, 16'h4df9, 16'h2f0e, 16'h4e6e, 16'hfffe, 16'h48e7 };

wire [15:0] K   = dw8 ? K_8 : turbo ? K_T : K_N;
localparam [2:0] KM7 = 3'( ( 2 * K_8 ) % 7 );      // board 8: 2K mod 7 (the 2/7 accumulator)

// 68000 bus decode
wire as        = !cpu_as_n;
wire iack      = as && cpu_fc == 3'b111;
wire iack7     = iack && cpu_a[3:1] == 3'd7;
wire iack_g    = iack && cpu_a[3:1] != 3'd0 && cpu_a[3:1] != 3'd7;   // a game interrupt, level 1-6
wire in_h      = cpu_a[23:5] == 19'h7F800;                     // $FF0000-$FF001F
wire in_v      = cpu_a[23:2] == 22'h00001F;                    // $00007C-$00007F
wire in_r      = cpu_a[23:3] == 21'h000000;                    // $000000-$000007: reset vectors
wire wr_w      = as && !cpu_rw && !cpu_uds_n && !cpu_lds_n;
wire ssp_hi    = wr_w && cpu_a[23:1] == 23'h7F8000;
wire ssp_lo    = wr_w && cpu_a[23:1] == 23'h7F8001;
wire fetch_out = as && cpu_rw && cpu_fc[1:0] == 2'b10 && !in_h;   // program fetch outside the handler

reg  serve_en = 1'b0, rvec = 1'b0, rmode = 1'b0;

reg  iack_l = 1'b0, rst_l = 1'b0;
always @(posedge clk) begin iack_l <= iack; rst_l <= reset; end

// E-counter mirror: fx68k's eCntr (0-9, one step per enPhi2, 0 under pwrUp), the same two statements
reg  [3:0] e_m = 4'd0;
always @(posedge clk) begin
    if ( reset || rst68 ) e_m <= 4'd0;
    if ( en2 ) e_m <= ( e_m == 4'd9 ) ? 4'd0 : e_m + 4'd1;
end
function [3:0] mod10(input [5:0] v);
    mod10 = ( v >= 6'd50 ) ? 4'(v - 6'd50) : ( v >= 6'd40 ) ? 4'(v - 6'd40) : ( v >= 6'd30 ) ? 4'(v - 6'd30) :
            ( v >= 6'd20 ) ? 4'(v - 6'd20) : ( v >= 6'd10 ) ? 4'(v - 6'd10) : v[3:0];
endfunction

// safe point (design 3.3 widened): a game IACK, or no interrupt possible so not in STOP (board 6's IPL1 ignores int_en)
wire irq_off = !int_en && ipl_idle && pcb != 4'd6;

// raster phase: clk_sys since the vblank rise, over the last frame length; with no raster (CRTC unset) a virtual frame;
// phi is 0 for one clock at each frame start
localparam [20:0] F0 = 21'd1048600;     // 280 x 3745: keeps the 10, 7, 5 and 4 clk grids and the 40-clk unset raster
reg        vbl_l = 1'b0;
reg [20:0] phi = 21'd0;
reg [20:0] fm  = 21'd0;
reg  [1:0] nv  = 2'd0;
reg [22:0] since = 23'd0;               // clk since the last vblank rise, saturating
reg        nv_clr = 1'b0;
wire       alive = nv[1] && !since[22];
wire [20:0] fl   = alive ? fm : F0;     // frame length in use
always @(posedge clk) begin
    vbl_l <= vbl;
    if ( vbl && !vbl_l ) begin
        phi <= 21'd0;
        fm  <= since[20:0] + 21'd1;     // measured by since: phi wraps until the raster is alive
        since <= 23'd0;
        if ( since[22:21] != 2'd0 ) nv <= 2'd1; else if ( nv != 2'd3 ) nv <= nv + 2'd1;   // a gap too long to measure starts over
    end else begin
        phi <= ( !alive && phi >= F0 - 21'd1 ) ? 21'd0 : phi + 21'd1;
        if ( !since[22] ) since <= since + 23'd1;
    end
    if ( reset || nv_clr ) nv <= 2'd0;
end

// board 8 DSP busy (high scores' port-B gate): set by a start command, cleared at the idle loop (020) after the handler (023)
reg dsp_busy = 1'b0, dsp_h = 1'b0;
assign dsp_busy_o = dsp_busy;
reg dsp_ld = 1'b0, dsp_busy_v = 1'b0, dsp_h_v = 1'b0;   // restore: both from the slot
always @(posedge clk) begin
    if ( reset ) begin
        dsp_busy <= 1'b0; dsp_h <= 1'b0;
    end else if ( dsp_ld ) begin
        dsp_busy <= dsp_busy_v; dsp_h <= dsp_h_v;
    end else begin
        if ( dsp_start && dsp_rom_loaded ) begin
            dsp_busy <= 1'b1; dsp_h <= 1'b0;
        end else if ( !dsp_men_n ) begin
            if ( dsp_pc == 12'h023 ) dsp_h <= 1'b1;
            if ( dsp_pc == 12'h020 && dsp_h ) dsp_busy <= 1'b0;
        end
    end
end

// Z80 park (design 3.3): T2 of a plain M1 (MREQ, not after CB/DD/ED/FD/FB, not halted), or held in reset
reg        z_cen_l = 1'b0, zm1_l = 1'b1;
reg  [7:0] zop = 8'h00;
wire       zstep   = z_cen && !z_cen_l;                         // a T80 step (first clock of each enable, as T80pa's CEN_pol)
wire       zt1     = zstep && !z_m1_n && zm1_l;                 // the step that ends T1 of an M1
wire       zt2     = zstep && !z_m1_n && !zm1_l;                // a later M1 step: the opcode is on z_din
wire       zop_ok  = zop != 8'hcb && zop != 8'hdd && zop != 8'hed && zop != 8'hfd && zop != 8'hfb;
wire       zfz     = zhold && z_cnt == 5'd2;                    // the counter does not advance this clock
always @(posedge clk) begin
    z_cen_l <= z_cen;
    if ( zstep ) zm1_l <= z_m1_n;
    if ( zt2 )   zop   <= z_din;
end

reg        zsearch = 1'b0, zpark = 1'b0, zseen = 1'b0, zin_rst = 1'b0;
reg [23:0] zcnt = 24'd0, zc = 24'd0;

// sequencer
reg  [25:0] tmr = 26'd0;
reg   [1:0] slot = 2'd0;
reg  [31:0] ssp = 32'd0;
reg   [8:0] vc_a0 = 9'd0, hc_a0 = 9'd0;
reg   [3:0] pix_a0 = 4'd0;
reg  [20:0] phi_rel = 21'd0;
reg  [20:0] fl_h = 21'd0;
reg   [2:0] acc_rel = 3'd0;
reg   [2:0] c10_h = 3'd0;
reg         phi1_h = 1'b0, phase8_h = 1'b0;
reg   [4:0] zcnt_h = 5'd0;
reg         frz = 1'b0, rel = 1'b0, exited = 1'b0, sp_off = 1'b0;
reg  [15:0] frz_dn = 16'd0;
reg  [24:0] z_dn = 25'd0;
reg         ms_start = 1'b0, ms_run = 1'b0, ms_abort = 1'b0;
wire        ms_busy;
reg   [3:0] e_a0 = 4'd0, e_h = 4'd0, w_e = 4'd0;   // E counter at A0 and at the hold; wait states in the tail
reg  [15:0] Kw = 16'd0;                 // K plus the tail's wait states
wire  [3:0] c68  = ( turbo && !dw8 ) ? 4'd4 : 4'd7;   // clk_sys per 68000 clock
wire  [3:0] w_s  = mod10( { 2'd0, e_a0 } + 6'd20 - { 2'd0, e_m } - { 2'd0, C_E } );
wire  [6:0] wc_s = w_s * c68;

// restore apply: the slot's flags, sub-steps of ST_R68 and ST_RWAIT
reg   [7:0] flg = 8'd0;                 // chunk 0 word 3
reg   [1:0] r68 = 2'd0;
reg   [2:0] z_s = 3'd0;
reg   [4:0] r_t = 5'd0;
reg   [3:0] lerr = 4'd0;                // apply: 1-9 the real pass's check, 15 a timeout (the sequence still completes)


// restore (design 3.5): the dry run reads the slot with every slave withholding writes; the core is not touched
localparam [1:0] L_IDLE = 2'd0, L_DRY = 2'd1, L_CHECK = 2'd2, L_APPLY = 2'd3;
reg   [1:0] lst = L_IDLE;
reg   [1:0] lres = 2'd0;                // last load: 1 valid and applied, 2 invalid
reg   [3:0] lcode = 4'd0;               // first failed check: 1-9 memory_stream, 10-13 chunk 0, 14 DSP ROM, 15 timeout
reg   [7:0] nload = 8'd0;               // loads ended
reg  [26:0] ltmr = 27'd0;               // load: dry-run timeout (0.12 s), then the wait for the frame measure (0.96 s)
reg         ms_rd = 1'b0, ms_rrun = 1'b0;
wire        ms_err;
wire  [3:0] ms_code;
wire        dry = lst == L_DRY;
wire        real_rd = st == ST_RSTR;    // the apply's read pass: the slaves' elements are written
reg   [3:0] c0_code = 4'd0;             // first failed chunk-0 word check
wire        ssp_ok, ph_ok, ph_reach;    // chunk 0's SSP and phases (below)

// stack write-back (from the safe point: the PC low word is pushed before the IACK; the last snoop per word wins):
// RAM gets back the 35 words below the SSP after the stream; the tail's pops are served from wb_new (the slot keeps the frame).
// A restore loads wb_new from chunk 4's frame and wb_old, wb_v from chunk 11.
reg  [15:0] wb_old [0:63];              // by word address [5:0]: the 35 are consecutive from the final SSP
reg  [15:0] wb_new [0:63];
reg  [63:0] wb_v = 64'd0;
reg         wcyc = 1'b0, snp = 1'b0, wb_srv = 1'b0;
reg   [5:0] snp_i = 6'd0, wb_c = 6'd0;
wire [13:0] wb_k  = cpu_a[14:1] - ssp[14:1];                    // word offset of a 68000 access from the SSP
wire [13:0] wb_wa = ssp[14:1] + { 8'd0, wb_c };                 // word being written back
wire        wb_hit = wb_srv && as && cpu_rw && ram_cs && wb_k < 14'd35 && wb_v[cpu_a[6:1]];
assign wb_snoop = ( st == ST_IACK || st == ST_HEAD ) && as && !cpu_rw && ram_cs && !wcyc;   // first clock of a write: DS not yet low

// chunk 0 word positions, shared by the writer (g), the dry run's check (c0_e) and the reader (c0_* registers)
localparam [3:0] W_MAGIC = 4'd0,  W_VER  = 4'd1,  W_BOARD = 4'd2,  W_FLAGS = 4'd3,  W_SSP_H = 4'd4,  W_SSP_L = 4'd5,
                 W_VC    = 4'd6,  W_HC   = 4'd7,  W_PIX   = 4'd8,  W_PH_H  = 4'd9,  W_PH_L  = 4'd10, W_FL_H  = 4'd11,
                 W_FL_L  = 4'd12, W_CNT  = 4'd13, W_ZC_L  = 4'd14, W_EWT   = 4'd15;
localparam [15:0] C0_MAGIC = 16'h5431, C0_VER = 16'h0008;   // "T1", version 8

// chunk 0 as memory_stream hands it to its slave: the dry run checks each word; both read passes keep the fields
reg   [7:0] c0_sh = 8'd0;
reg  [15:0] c0_sl = 16'd0, c0_s4 = 16'd0, c0_flags = 16'd0, c0_pix = 16'd0, c0_cnt = 16'd0, c0_zcl = 16'd0, c0_ewt = 16'd0;
reg  [15:0] c0_phh = 16'd0, c0_flh = 16'd0;
reg  [20:0] c0_ph = 21'd0, c0_fl = 21'd0;

// chunk writes of the apply's read pass (memory_stream scatter; each element is presented until the slave's ack)
// interface instances ahead of their first use (Quartus 17 rejects forward references)
ssbus_if ssbus();
ssbus_if ssb[13]();
wire        sw   = real_rd && ssbus.write && !ssbus.query;
wire  [7:0] ssel = ssbus.select;
wire        sw4  = sw && ssel == 8'd4;
wire [13:0] c4_k = ssbus.addr[13:0] - c0_sl[14:1];              // chunk 4 element offset from the slot's SSP
wire [13:0] c11_wa = c0_sl[14:1] + ssbus.addr[13:0];            // chunk 11 element k: the word at SSP + k

assign wb_we  = ( st == ST_WB && wb_c < 6'd35 && wb_v[wb_wa[5:0]] ) || sw4;
assign wb_d   = sw4 ? ssbus.data[15:0] : wb_old[wb_wa[5:0]];
assign rg_we  = sw && ssel == 8'd1 && ssbus.addr[4:0] < 5'd24;
assign rg_a   = ssbus.addr[4:0];
assign rg_d   = ssbus.data[15:0];
assign ram_we = { sw && ssel == 8'd10, sw && ssel == 8'd9, sw && ssel == 8'd8, sw && ssel == 8'd7, sw && ssel == 8'd6,
                  sw && ssel == 8'd5, 1'b0, sw && ssel == 8'd3 };
assign ram_d  = ssbus.data;

always @(posedge clk) begin
    snp <= 1'b0;
    if ( !as ) wcyc <= 1'b0;
    if ( wb_snoop ) begin wcyc <= 1'b1; snp <= 1'b1; snp_i <= cpu_a[6:1]; end
    if ( snp ) begin wb_old[snp_i] <= dw8 ? q_work : q_work_b; wb_v[snp_i] <= 1'b1; end   // board 8: port A (B is the DSP's)
    if ( ( st == ST_IACK || st == ST_HEAD ) && wr_w && ram_cs ) wb_new[cpu_a[6:1]] <= cpu_dout;
    if ( st == ST_SAFE || st == ST_RFRZ ) wb_v <= 64'd0;
    if ( sw4 && c4_k < 14'd35 ) wb_new[ssbus.addr[5:0]] <= ssbus.data[15:0];
    if ( sw && ssel == 8'd11 && ssbus.addr[5:0] < 6'd35 ) begin
        wb_old[c11_wa[5:0]] <= ssbus.data[15:0]; wb_v[c11_wa[5:0]] <= ssbus.data[16];
    end
    if ( sw && ssel == 8'd2 && ssbus.addr[3:0] < 4'd14 ) dir[ { ssbus.addr[3:0], 4'd0 } +: 16 ] <= ssbus.data[15:0];
    zhd_we <= sw && ssel == 8'd2 && ssbus.addr[3:0] == 4'd14;
    if ( sw && ssel == 8'd2 && ssbus.addr[3:0] == 4'd14 ) zhd <= ssbus.data[15:0];
end

// E-counter wait states: DTACK held off for the first k+1 enPhi2 samples of one bus cycle (the second sample is the first
// checked), so the cycle gains k 68000 clocks; the cycle is the first tail stack read (save, restore) or the first reset vector
reg         dw_arm = 1'b0, dw_tail = 1'b0, dw_on = 1'b0;
reg   [3:0] dw_k = 4'd0, dw_c = 4'd0;
wire        dw_q = as && cpu_rw && ( dw_tail ? wb_hit : ( rvec && in_r ) );
assign dwait = dw_on && dw_c <= dw_k;

assign serve      = ( serve_en && as && cpu_rw && cpu_fc != 3'b111 && ( in_h || ( in_v && !rmode ) || ( in_r && rvec ) ) ) || wb_hit;
assign serve_data = wb_hit ? wb_new[cpu_a[6:1]] :
                    ( in_r && rvec ) ? ( cpu_a[2] ? ( cpu_a[1] ? 16'h0008 : 16'h00ff ) : ( cpu_a[1] ? ssp[15:0] : ssp[31:16] ) ) :
                    in_v ? ( cpu_a[1] ? 16'h0000 : 16'h00ff ) : HANDLER[ { cpu_a[4:1], 4'd0 } +: 16 ];

assign irq_frz = frz || ( st == ST_IACK && iack7 );
assign dsp_frz = dw8 && irq_frz;   // the DSP keeps the machine's time shift D; a restore writes it while frozen

wire        safe   = ( ( iack_g && !iack_l ) || irq_off ) && ( !dw8 || !dsp_halt );   // the DSP may be inside a call (M3)
wire [20:0] k21    = { 5'd0, K };
wire  [3:0] acc_s  = { 1'b0, dw_acc } + { 1'b0, 3'd7 - KM7 };
wire        at_rel = phi == phi_rel && ( !dw8 || dw_acc == acc_rel || tmr[24] );
wire        settled = alive || since[22];   // restore: two vblank rises since the CRTC load, or no raster
// SDRAM-side sync at each frame start of the hold (renderer idle in vblank, 68000 held or on served words): refresh counter
// held at 0 for 32 clk, ROM controller and caches reset, so the save and the restore leave it in one state; the release
// needs one at the start of its own frame (a restore only once its raster has settled, in ST_HOLD)
wire        sync_el = rmode ? st == ST_HOLD : ( st == ST_HEAD || st == ST_PARK || st == ST_TQ || st == ST_STREAM || st == ST_WB ||
                                                st == ST_HOLD );
reg         sync_ok = 1'b0;
reg   [4:0] sync_c = 5'd0;
wire        sync_now = sync_ok || ( phi == 21'd0 && sync_el );

// chunk 0 fields as either read pass handed them over (captured below)
wire [15:0] Ks   = dw8 ? K_8 : c0_flags[5] ? K_T : K_N;            // K of the saving run's speed
wire  [3:0] c68s = ( c0_flags[5] && !dw8 ) ? 4'd4 : 4'd7;
wire  [3:0] w_r  = mod10( { 2'd0, c0_ewt[11:8] } + 6'd10 - { 2'd0, N_R } );   // restore: wait states to reach the saved E

always @(posedge clk) begin
    ms_abort <= 1'b0;
    invalid <= 1'b0;
    phi_flip <= 1'b0;
    dirset <= 1'b0;
    dsp_ld <= 1'b0;
    nv_clr <= 1'b0;
    hs_ld <= 1'b0;
    save_fail <= 1'b0;
    save_ok <= 1'b0;
    cancel <= 1'b0;
    rate_bad <= 1'b0;
    apply_fail <= 1'b0;
    if ( st != ST_IDLE && !pause_cpu ) tmr <= tmr + 26'd1;

    // SDRAM-side sync window
    if ( phi == 21'd0 ) begin
        sync_ok <= sync_el;
        if ( sync_el ) begin sdsync <= 1'b1; sync_c <= 5'd31; end
    end else if ( sync_c != 5'd0 ) begin
        sync_c <= sync_c - 5'd1;
    end else begin
        sdsync <= 1'b0;
    end

    // E-counter wait states
    if ( dw_on ) begin
        if ( !as ) dw_on <= 1'b0;
        else if ( en2 && dw_c != 4'd15 ) dw_c <= dw_c + 4'd1;
    end else if ( dw_arm && dw_q ) begin
        dw_on <= 1'b1; dw_arm <= 1'b0; dw_c <= 4'd0;
    end

    if ( reset ) begin
        cancel <= ( st != ST_IDLE || lst != L_IDLE ) && st != ST_FAIL && !rst_l;   // once, at the reset's first clock
        st <= ST_IDLE; ipl7 <= 1'b0; serve_en <= 1'b0; hold68 <= 1'b0; zhold <= 1'b0; frz <= 1'b0; rel <= 1'b0;
        ram_own <= 1'b0; ms_start <= 1'b0; ms_run <= 1'b0; zsearch <= 1'b0; zpark <= 1'b0; zseen <= 1'b0; tmr <= 26'd0;
        wb_srv <= 1'b0; lst <= L_IDLE; ms_rd <= 1'b0; ms_rrun <= 1'b0;
        rst68 <= 1'b0; as_mask <= 1'b0; rvec <= 1'b0; rmode <= 1'b0; zrst <= 1'b0; opl_halt <= 1'b0; sdsync <= 1'b0; sync_ok <= 1'b0;
        dw_arm <= 1'b0; dw_on <= 1'b0;
    end else begin
        // Z80 park search from A0; zc = clocks from A0 to the first held clock
        if ( zsearch && !zpark ) begin
            if ( !z_rst_n ) begin
                zpark <= 1'b1; zhold <= 1'b1; zin_rst <= 1'b1;
            end else if ( z_park_en && zt1 && !z_mreq_n && z_halt_n && zop_ok ) begin
                zpark <= 1'b1; zhold <= 1'b1;
            end
        end
        if ( zsearch && !zseen ) begin
            if ( zfz ) begin zc <= zcnt + 24'd1; zseen <= 1'b1; zcnt_h <= z_cnt; end
            else zcnt <= zcnt + 24'd1;
        end

        // after the release: interrupt logic and Z80 resume D clocks after they stopped
        if ( rel ) begin
            if ( frz_dn != 16'd0 ) frz_dn <= frz_dn - 16'd1;
            if ( frz_dn == 16'd1 ) frz <= 1'b0;
            if ( z_dn != 25'd0 ) z_dn <= z_dn - 25'd1;
            if ( z_dn == 25'd1 ) zhold <= 1'b0;
        end

        case ( st )
        ST_IDLE: begin
            if ( save_req && lst == L_IDLE ) begin
                slot <= req_slot; st <= ST_SAFE; tmr <= 26'd0;
            end
        end

        ST_SAFE: begin   // a game IACK, or interrupts off; board 8 also DSP idle; no high-score burst
            if ( safe && !hs_busy ) begin
                ipl7 <= 1'b1; sp_off <= irq_off; st <= ST_IACK; tmr <= 26'd0;
            end else if ( tmr[25] ) begin   // 0.48 s
                res <= 3'd2; st <= ST_IDLE; nsave <= nsave + 8'd1; save_fail <= 1'b1;
            end
        end

        ST_IACK: begin   // A0: record the raster and counters, freeze the interrupt logic, serve the vector
            if ( iack7 ) begin
                ipl7 <= 1'b0; frz <= 1'b1; serve_en <= 1'b1; rel <= 1'b0; exited <= 1'b0;
                vc_a0 <= vc; hc_a0 <= hc; pix_a0 <= pix; e_a0 <= e_m;
                phi_rel <= ( phi >= k21 ) ? phi - k21 : phi + fl - k21;
                fl_h <= fl;
                acc_rel <= ( acc_s >= 4'd7 ) ? 3'( acc_s - 4'd7 ) : acc_s[2:0];
                zsearch <= 1'b1; zpark <= 1'b0; zseen <= 1'b0; zin_rst <= 1'b0; zcnt <= 24'd0; zc <= 24'd0;
                st <= ST_HEAD; tmr <= 26'd0;
            end else if ( tmr[20] ) begin
                ipl7 <= 1'b0; res <= 3'd3; st <= ST_IDLE; nsave <= nsave + 8'd1; save_fail <= 1'b1;
            end
        end

        ST_HEAD: begin   // handler pushes the registers; its SSP write ends the head
            if ( ssp_hi ) ssp[31:16] <= cpu_dout;
            if ( ssp_lo ) begin
                ssp[15:0] <= cpu_dout; hold68 <= 1'b1; st <= ST_PARK; tmr <= 26'd0;
            end
        end

        ST_PARK: begin   // wait for the 68000 hold (clk10_count at 0 on boards 0-7) and the Z80 to stop
            c10_h <= c10; phi1_h <= phi1; phase8_h <= phase8;
            if ( zseen && ( dw8 || c10 == 3'd0 ) ) begin
                // E counter: w_e tail wait states bring it back to its phase at the exception start; T moves w_e clocks earlier
                e_h <= e_m; w_e <= w_s; Kw <= K + { 9'd0, wc_s };
                phi_rel <= ( phi_rel >= { 14'd0, wc_s } ) ? phi_rel - { 14'd0, wc_s } : phi_rel + fl_h - { 14'd0, wc_s };
                opl_halt <= 1'b1; st <= ST_TQ; tmr <= 26'd0;
            end else if ( tmr[23] ) begin
                res <= 3'd4; zsearch <= 1'b0; zhold <= 1'b0; zpark <= 1'b1; ram_own <= 1'b1; wb_c <= 6'd0; st <= ST_WB;
                w_e <= 4'd0; Kw <= K;
            end
        end

        ST_TQ: begin   // the OPL2 halts at its next idle point (within one sample; the Z80 is parked), then the stream
            if ( opl_frozen || tmr[23] ) begin
                ram_own <= 1'b1; ms_start <= 1'b1; ms_run <= 1'b0; st <= ST_STREAM; tmr <= 26'd0;
            end
        end

        ST_STREAM: begin   // memory_stream writes the slot (zero length first)
            if ( ms_start && ms_busy ) begin ms_start <= 1'b0; ms_run <= 1'b1; end
            if ( ms_run && !ms_busy ) begin
                ms_run <= 1'b0; res <= 3'd1; wb_c <= 6'd0; st <= ST_WB;
            end else if ( tmr[23] ) begin
                ms_abort <= 1'b1; ms_start <= 1'b0; ms_run <= 1'b0; res <= 3'd5; wb_c <= 6'd0; st <= ST_WB;
            end
        end

        ST_WB: begin   // the overwritten stack words back into RAM through port A, one a clock
            if ( wb_c == 6'd35 ) begin
                ram_own <= 1'b0; tmr <= 26'd0;
                if ( rmode ) begin st <= ST_R68; r68 <= 2'd0; end
                else st <= ST_HOLD;
            end else begin
                wb_c <= wb_c + 6'd1;
            end
        end

        ST_HOLD: begin   // release when the raster is Kw clk_sys before its A0 position (board 8: and the 2/7 grid), synced
            if ( ( at_rel && sync_now ) || tmr[25] ) begin
                if ( !( at_rel && sync_now ) && !rmode && res == 3'd1 ) res <= 3'd6;   // written, released late
                if ( !( at_rel && sync_now ) && rmode ) lerr <= 4'd15;
                hold68 <= 1'b0; rel <= 1'b1; wb_srv <= 1'b1; frz_dn <= Kw - 16'd1; z_dn <= { 9'd0, Kw } + { 1'b0, zc } - 25'd1;
                dw_arm <= w_e != 4'd0; dw_k <= w_e; dw_tail <= 1'b1;
                opl_halt <= 1'b0;   // the OPL2 runs on from here on save and restore (the Z80 is held Kw + zc)
                st <= ST_EXIT;
            end
        end

        ST_EXIT: begin   // handler tail runs; serve until the first fetch outside it
            if ( fetch_out ) begin serve_en <= 1'b0; wb_srv <= 1'b0; exited <= 1'b1; end
            if ( ( exited || fetch_out ) && !frz && !zhold ) begin
                rel <= 1'b0; zsearch <= 1'b0; st <= ST_IDLE;
                if ( rmode ) begin
                    rmode <= 1'b0; lst <= L_IDLE; nload <= nload + 8'd1;
                    lres <= 2'd1; lcode <= lerr;
                end else begin
                    nsave <= nsave + 8'd1;
                    save_fail <= res == 3'd4 || res == 3'd5;   // park or stream timeout: the slot was not written
                    save_ok   <= !( res == 3'd4 || res == 3'd5 );
                end
            end
        end

        // restore apply (step 7): freeze as on save, every chip but the video and the OPL2 (halted) into reset, then the slot's real read pass
        ST_RFRZ: begin
            if ( tmr >= 26'd128 && ( dw8 || c10 == 3'd0 ) && zfz && opl_frozen ) begin
                ram_own <= 1'b1; ms_rd <= 1'b1; ms_rrun <= 1'b0; st <= ST_RSTR; tmr <= 26'd0;
            end
        end

        ST_RSTR: begin   // every chunk written; then the SSP, raster target and counters from chunk 0, the CRTC settles
            if ( ms_rd && ms_busy ) begin ms_rd <= 1'b0; ms_rrun <= 1'b1; end
            if ( ( ( ms_rrun && !ms_busy ) && ms_err ) || ( !( ms_rrun && !ms_busy ) && tmr[23] ) ) begin
                // the machine is partly written: keep it held, clear the high scores' table state (no capture of this
                // RAM at the reset) and have the core reset (top level), with a message
                if ( !( ms_rrun && !ms_busy ) ) begin ms_abort <= 1'b1; lerr <= 4'd15; end else lerr <= ms_code;
                ms_rd <= 1'b0; ms_rrun <= 1'b0;
                hs_ld <= 1'b1; hs_v <= 18'd0;
                lres <= 2'd2; lcode <= ( !( ms_rrun && !ms_busy ) ) ? 4'd15 : ms_code; nload <= nload + 8'd1;
                apply_fail <= 1'b1; st <= ST_FAIL;
            end else if ( ms_rrun && !ms_busy ) begin
                ms_rd <= 1'b0; ms_rrun <= 1'b0;
                ssp <= { c0_s4, c0_sl }; phi_rel <= c0_ph; fl_h <= c0_fl; flg <= c0_flags[7:0];
                acc_rel <= c0_cnt[7:5]; phase8_h <= c0_cnt[4]; phi1_h <= c0_cnt[3]; zcnt_h <= c0_cnt[12:8];
                zc <= { c0_ewt[7:0], c0_zcl }; e_h <= c0_ewt[11:8]; w_e <= c0_ewt[15:12];
                Kw <= Ks + { 9'd0, 7'( c0_ewt[15:12] * c68s ) };
                zin_rst <= c0_flags[0]; sp_off <= c0_flags[3];
                dsp_ld <= 1'b1; dsp_busy_v <= c0_flags[2]; dsp_h_v <= c0_flags[7];
                hs_ld <= 1'b1; hs_v <= { c0_flh[11:5], c0_phh[15:5] };
                nv_clr <= 1'b1;
                wb_c <= 6'd0; st <= ST_WB;
            end
        end

        ST_R68: begin   // the 68000 from reset: served vectors (SSP, PC $FF0008), lea, the SSP write, then held as on save
            case ( r68 )
            2'd0: begin   // still in reset: the 10 MHz enable pattern to the saved phase (fixed since power-up otherwise)
                phi_flip <= !dw8 && !turbo && phi1 != phi1_h; r68 <= 2'd1;
            end
            2'd1: begin
                rst68 <= 1'b0; as_mask <= 1'b0; hold68 <= 1'b0; serve_en <= 1'b1; rvec <= 1'b1; exited <= 1'b0; rel <= 1'b0;
                dw_arm <= w_r != 4'd0; dw_k <= w_r; dw_tail <= 1'b0; tmr <= 26'd0; r68 <= 2'd2;
            end
            2'd2: begin
                if ( ssp_lo ) begin hold68 <= 1'b1; rvec <= 1'b0; r68 <= 2'd3; end
            end
            default: begin
                if ( dw8 || c10 == 3'd0 ) begin
                    c10_h <= c10;
                    zrst <= 1'b0;
                    z_s <= 3'd0; r_t <= 5'd0;
                    st <= ST_RWAIT; tmr <= 26'd0;
                end
            end
            endcase
            if ( r68 >= 2'd2 && tmr[20] ) begin   // the 68000 never reached the SSP write: the apply has failed, as above
                hold68 <= 1'b1; rvec <= 1'b0; serve_en <= 1'b0;
                hs_ld <= 1'b1; hs_v <= 18'd0;
                lres <= 2'd2; lcode <= 4'd15; nload <= nload + 8'd1; apply_fail <= 1'b1; st <= ST_FAIL;
            end
        end

        ST_RWAIT: begin   // Z80 DIRSet and two steps to T2, raster settled (the OPL2 and the DSP are written and frozen)
            if ( r_t != 5'd31 ) r_t <= r_t + 5'd1;
            // Z80: out of reset, DIRSet with the saved REG, two steps (reset to T1, T1 to T2) and held at 2 as on save
            case ( z_s )
            3'd0: if ( r_t == 5'd4 ) z_s <= zin_rst ? 3'd6 : 3'd1;
            3'd1: begin dirset <= 1'b1; z_s <= 3'd2; end
            3'd2, 3'd4: if ( zfz ) begin zhold <= 1'b0; z_s <= z_s + 3'd1; end
            3'd3, 3'd5: begin zhold <= 1'b1; if ( zfz ) z_s <= z_s + 3'd1; end
            default: ;
            endcase
            if ( z_s == 3'd6 && settled ) begin
                st <= ST_HOLD; tmr <= 26'd0;
            end else if ( tmr[24] ) begin
                zhold <= 1'b1; lerr <= 4'd15; st <= ST_HOLD; tmr <= 26'd0;
            end
        end

        ST_FAIL: ;   // held until the core reset (requested by apply_fail) clears the sequencer
        default: ;
        endcase

        // load: the dry run drives nothing the core sees (it only shares DDRAM, at the lowest priority); a pass applies
        case ( lst )
        L_IDLE: begin
            if ( load_req && !save_req && st == ST_IDLE ) begin
                slot <= req_slot; ltmr <= 27'd0;
                if ( dw8 && !dsp_rom_loaded ) begin   // board 8 cannot restore without its DSP ROM
                    lcode <= 4'd14; lres <= 2'd2; invalid <= 1'b1; nload <= nload + 8'd1;
                end else begin
                    ms_rd <= 1'b1; ms_rrun <= 1'b0; lst <= L_DRY;
                end
            end
        end

        L_DRY: begin   // memory_stream reads and checks the slot; each slave acknowledges and writes nothing
            ltmr <= ltmr + 27'd1;
            if ( ms_rd && ms_busy ) begin ms_rd <= 1'b0; ms_rrun <= 1'b1; end
            if ( ms_rrun && !ms_busy ) begin
                ms_rrun <= 1'b0; lst <= L_CHECK; ltmr <= 27'd0;
            end else if ( ltmr[23] ) begin   // 0.12 s
                ms_abort <= 1'b1; ms_rd <= 1'b0; ms_rrun <= 1'b0;
                lcode <= 4'd15; lres <= 2'd2; invalid <= 1'b1; nload <= nload + 8'd1; lst <= L_IDLE;
            end
        end

        L_CHECK: begin   // first failure: the stream's checks, chunk 0's words, then its SSP and phases
            lcode <= ms_err ? ms_code : ( c0_code != 4'd0 ) ? c0_code : !ssp_ok ? 4'd12 : !( ph_ok && ph_reach ) ? 4'd13 : 4'd0;
            if ( ms_err || c0_code != 4'd0 || !ssp_ok || !ph_ok ) begin
                lres <= 2'd2; invalid <= 1'b1; nload <= nload + 8'd1; lst <= L_IDLE;
            end else if ( !alive && c0_fl != F0 && !ltmr[26] ) begin
                // the slot's frame was measured but this raster's is not yet (two frame starts after a reset or a CRTC
                // load): wait for it before judging the release point, at most 0.96 s
                ltmr <= ltmr + 27'd1;
            end else if ( !ph_reach ) begin   // valid, but this frame is too short to reach its release point
                lres <= 2'd2; rate_bad <= 1'b1; nload <= nload + 8'd1; lst <= L_IDLE;
            end else if ( st == ST_IDLE && !save_req && !hs_busy ) begin
                // apply: hold and freeze as on save; 68000 (AS masked) and Z80 held in reset, the OPL2 halted, the DSP frozen (frz)
                lst <= L_APPLY; rmode <= 1'b1; lerr <= 4'd0; st <= ST_RFRZ; tmr <= 26'd0;
                hold68 <= 1'b1; rst68 <= 1'b1; as_mask <= 1'b1; zhold <= 1'b1; zrst <= 1'b1; frz <= 1'b1; opl_halt <= 1'b1;
                serve_en <= 1'b0; rvec <= 1'b0; rel <= 1'b0; wb_srv <= 1'b0; zsearch <= 1'b0; dw_arm <= 1'b0;
            end
        end

        default: ;   // L_APPLY: the sequencer above ends it
        endcase
    end
end

// memory_stream and the chunk slaves (table 2.7)
ddr_if   ddr_ss();

ssbus_mux #(.COUNT(13)) ssmux ( .clk(clk), .slave(ssbus), .masters(ssb) );

save_state_data save_state_data
(
    .clk         ( clk ),
    .reset       ( reset | ms_abort ),
    .ddr         ( ddr_ss ),
    .read_start  ( ms_rd ),
    .write_start ( ms_start ),
    .index       ( slot ),
    .busy        ( ms_busy ),
    .chunk_mask  ( { 19'd0, dw8, 1'b1, pcb == 4'd7, 10'h3FF } ),   // chunks 0-12, 10 on board 7 only, 12 on board 8 only
    .error       ( ms_err ),
    .error_code  ( ms_code ),
    .ssbus       ( ssbus )
);

assign ddr_rd       = ddr_ss.read;
assign ddr_we       = ddr_ss.write;
assign ddr_addr     = ddr_ss.addr[31:3];
assign ddr_din      = ddr_ss.wdata;
assign ddr_be       = ddr_ss.byteenable;
assign ddr_burstcnt = ddr_ss.burstcnt;
assign ddr_ss.busy        = ddr_busy;
assign ddr_ss.rdata       = ddr_dout;
assign ddr_ss.rdata_ready = ddr_dout_ready;

assign ram_a = ( st == ST_WB ) ? { 2'd0, wb_wa } : ssbus.addr[15:0];
assign busy  = st != ST_IDLE || lst != L_IDLE;

// chunk 0 as either read pass hands it to its slave: the dry run checks each word on arrival (version 8 fields)
wire        c0_w = ( dry || real_rd ) && ssbus.write && !ssbus.query && ssbus.select == 8'd0;
wire  [3:0] c0_a = ssbus.addr[3:0];
wire [15:0] c0_d = ssbus.data[15:0];
wire  [3:0] c0_e =
    ( c0_a == W_MAGIC && c0_d != C0_MAGIC ) ? 4'd10 :                                   // magic "T1"
    ( c0_a == W_VER && c0_d != C0_VER ) ? 4'd10 :                                       // version
    ( c0_a == W_BOARD && c0_d != { 12'd0, pcb } ) ? 4'd11 :                             // board id
    ( c0_a == W_FLAGS && ( c0_d[15:8] != 8'd0 || c0_d[1] || c0_d[6] != dw8 || ( !dw8 && ( c0_d[7] || c0_d[2] ) ) ) ) ? 4'd10 :  // flags
    ( ( c0_a == W_VC || c0_a == W_HC ) && c0_d[15:9] != 7'd0 ) ? 4'd13 :               // vc, hc: 9-bit counters
    ( c0_a == W_PIX && ( c0_d[3:0] > 4'd9 || c0_d[15:4] != 12'd0 ) ) ? 4'd13 :         // pixel phase 0-9
    ( c0_a == W_FL_H && c0_d[15:12] != 4'd0 ) ? 4'd13 :                                 // W_PH_H, W_FL_H: 21-bit phase, length; high scores
    ( c0_a == W_CNT && ( c0_d[15:13] != 3'd0 || c0_d[12:8] > 5'd19 || c0_d[7:5] > 3'd6 ||
                         ( !dw8 && c0_d[2:0] != 3'd0 ) ) ) ? 4'd13 :                      // Z80 0-19, grid 0-6, clk10 held at 0
    ( c0_a == W_EWT && ( c0_d[15:12] > 4'd9 || c0_d[11:8] > 4'd9 ) ) ? 4'd13 : 4'd0;  // E counter, wait states 0-9
always @(posedge clk) begin
    if ( lst == L_IDLE ) c0_code <= 4'd0;
    else if ( c0_w ) begin
        if ( c0_code == 4'd0 && dry ) c0_code <= c0_e;
        case ( c0_a )
        W_FLAGS: c0_flags <= c0_d;
        W_SSP_H: begin c0_sh <= c0_d[7:0]; c0_s4 <= c0_d; end
        W_SSP_L: c0_sl <= c0_d;
        W_PIX:   c0_pix <= c0_d;
        W_PH_H:  begin c0_ph[20:16] <= c0_d[4:0]; c0_phh <= c0_d; end
        W_PH_L:  c0_ph[15:0]  <= c0_d;
        W_FL_H:  begin c0_fl[20:16] <= c0_d[4:0]; c0_flh <= c0_d; end
        W_FL_L:  c0_fl[15:0]  <= c0_d;
        W_CNT:   c0_cnt <= c0_d;
        W_ZC_L:  c0_zcl <= c0_d;
        W_EWT:   c0_ewt <= c0_d;
        default: ;
        endcase
    end
end

// work RAM per board (rtl/chip_select.v ram_cs): the SSP needs the 70-byte frame inside it
wire [23:0] wr_base = ( pcb == 4'd2 ) ? 24'h240000 : ( pcb == 4'd3 ) ? 24'h040000 : ( pcb == 4'd5 ) ? 24'h480000 :
                      ( pcb == 4'd6 ) ? 24'h0C0000 : ( pcb == 4'd8 ) ? 24'hC00000 : 24'h080000;
wire [23:0] wr_end  = wr_base + ( ( pcb <= 4'd1 || pcb == 4'd3 || pcb == 4'd5 ) ? 24'h008000 : 24'h004000 );
wire [23:0] c0_ssp  = { c0_sh, c0_sl };
assign      ssp_ok  = !c0_sl[0] && c0_ssp >= wr_base && c0_ssp + 24'd70 <= wr_end;
assign      ph_ok   = c0_fl != 21'd0 && c0_ph < c0_fl;
assign      ph_reach = c0_ph < fl;     // the release phase occurs in this raster's frame (NTSC frames are shorter)

// chunk 0 (version 8): magic, version, board, flags, SSP, raster at A0, release target, frame length,
// counters, Z80 offset, E counter at the hold and the tail's wait states; high-score state in words 9 and 11;
// chunk 2 word 14: the HD647180 bus state; version 7: chunk 3 is opl2_fpga's state (M2), word 3 bits 9-8 spare;
// version 8: chunk 12 is the DSP's state (M3), word 3 bit 7 / bit 2 the busy tracker, word 8 bits 15-4 spare
wire [15:0] flags = { 8'd0, dsp_h, dw8, turbo, dsp_rom_loaded, sp_off, dsp_busy, 1'b0, zin_rst };
wire [255:0] g;   // word n at g[16n +: 16]
assign g[ W_MAGIC * 16 +: 16 ] = C0_MAGIC;
assign g[ W_VER   * 16 +: 16 ] = C0_VER;
assign g[ W_BOARD * 16 +: 16 ] = { 12'd0, pcb };
assign g[ W_FLAGS * 16 +: 16 ] = flags;
assign g[ W_SSP_H * 16 +: 16 ] = ssp[31:16];
assign g[ W_SSP_L * 16 +: 16 ] = ssp[15:0];
assign g[ W_VC    * 16 +: 16 ] = { 7'd0, vc_a0 };
assign g[ W_HC    * 16 +: 16 ] = { 7'd0, hc_a0 };
assign g[ W_PIX   * 16 +: 16 ] = { 12'd0, pix_a0 };
assign g[ W_PH_H  * 16 +: 16 ] = { hs_st[10:0], phi_rel[20:16] };
assign g[ W_PH_L  * 16 +: 16 ] = phi_rel[15:0];
assign g[ W_FL_H  * 16 +: 16 ] = { 4'd0, hs_st[17:11], fl_h[20:16] };
assign g[ W_FL_L  * 16 +: 16 ] = fl_h[15:0];
assign g[ W_CNT   * 16 +: 16 ] = { 3'd0, zcnt_h, acc_rel, phase8_h, phi1_h, c10_h };
assign g[ W_ZC_L  * 16 +: 16 ] = zc[15:0];
assign g[ W_EWT   * 16 +: 16 ] = { w_e, e_h, zc[23:16] };
wire [15:0] z_w = ( ram_a[3:0] < 4'd14 ) ? 16'( z_reg >> { ram_a[3:0], 4'd0 } ) : ( ram_a[3:0] == 4'd14 ) ? z_hd : 16'd0;

t1_ss_slave #(.IDX(0),  .COUNT(16),    .WIDTH(1), .LAT(0)) ss0  ( .clk(clk), .en(1'b1), .ssbus(ssb[0]),  .q( { 48'd0, g[ { ram_a[3:0], 4'd0 } +: 16 ] } ) );
t1_ss_slave #(.IDX(1),  .COUNT(24),    .WIDTH(1), .LAT(0)) ss1  ( .clk(clk), .en(1'b1), .ssbus(ssb[1]),  .q( { 48'd0, ( ram_a[4:0] < 5'd24 ) ? regs[ { ram_a[4:0], 4'd0 } +: 16 ] : 16'd0 } ) );
t1_ss_slave #(.IDX(2),  .COUNT(16),    .WIDTH(1), .LAT(0)) ss2  ( .clk(clk), .en(1'b1), .ssbus(ssb[2]),  .q( { 48'd0, z_w } ) );
t1_ss_slave #(.IDX(3),  .COUNT(384),   .WIDTH(2), .LAT(4)) ss3  ( .clk(clk), .en(1'b1), .ssbus(ssb[3]),  .q( { 32'd0, q_opl } ) );
t1_ss_slave #(.IDX(4),  .COUNT(16384), .WIDTH(1), .LAT(1)) ss4  ( .clk(clk), .en(1'b1), .ssbus(ssb[4]),  .q( { 48'd0, q_work } ) );
t1_ss_slave #(.IDX(5),  .COUNT(32768), .WIDTH(0), .LAT(1)) ss5  ( .clk(clk), .en(1'b1), .ssbus(ssb[5]),  .q( { 56'd0, q_shared } ) );
t1_ss_slave #(.IDX(6),  .COUNT(16384), .WIDTH(2), .LAT(1)) ss6  ( .clk(clk), .en(1'b1), .ssbus(ssb[6]),  .q( { 32'd0, q_tile } ) );
t1_ss_slave #(.IDX(7),  .COUNT(256),   .WIDTH(3), .LAT(1)) ss7  ( .clk(clk), .en(1'b1), .ssbus(ssb[7]),  .q( q_spr ) );
t1_ss_slave #(.IDX(8),  .COUNT(256),   .WIDTH(1), .LAT(1)) ss8  ( .clk(clk), .en(1'b1), .ssbus(ssb[8]),  .q( { 48'd0, q_size } ) );
t1_ss_slave #(.IDX(9),  .COUNT(1024),  .WIDTH(2), .LAT(1)) ss9  ( .clk(clk), .en(1'b1), .ssbus(ssb[9]),  .q( { 32'd0, q_pal } ) );
t1_ss_slave #(.IDX(10), .COUNT(2048),  .WIDTH(1), .LAT(1)) ss10 ( .clk(clk), .en(pcb == 4'd7), .ssbus(ssb[10]), .q( { 48'd0, q_scu } ) );

// chunk 12 (board 8): the DSP through its state port while frozen; elements 0-143 data RAM, 144-164 port words 100-114
wire [8:0] dsp_k = ssbus.addr[8:0];
assign dsp_ss_a  = ( dsp_k < 9'd144 ) ? dsp_k : dsp_k + 9'd112;
assign dsp_ss_en = ( st == ST_STREAM || real_rd ) && ssbus.select == 8'd12 && ( ssbus.read || ssbus.write ) && !ssbus.query;
assign dsp_ss_we = sw && ssel == 8'd12;
assign dsp_ss_d  = ssbus.data[15:0];
t1_ss_slave #(.IDX(12), .COUNT(165),   .WIDTH(1), .LAT(3)) ss12 ( .clk(clk), .en(dw8), .ssbus(ssb[12]), .q( { 48'd0, q_dsp } ) );

// chunk 11: the 35 words below the SSP as the game had them, {valid, word} from the SSP up (a restore writes them back too)
wire [13:0] c11_a = ssp[14:1] + ram_a[13:0];
wire [31:0] c11_q = ( ram_a[5:0] < 6'd35 ) ? { 15'd0, wb_v[c11_a[5:0]], wb_old[c11_a[5:0]] } : 32'd0;
t1_ss_slave #(.IDX(11), .COUNT(36),    .WIDTH(2), .LAT(0)) ss11 ( .clk(clk), .en(1'b1), .ssbus(ssb[11]), .q( { 32'd0, c11_q } ) );

endmodule


// one chunk: answers the query (when en) and each save-pass read LAT (0-7) clocks after the address; on a read pass it
// acknowledges each element (the dry run withholds it; the apply's writes are decoded in t1_ss)
module t1_ss_slave #(parameter IDX = 0, parameter [31:0] COUNT = 32'd1, parameter WIDTH = 1, parameter LAT = 1)
(
    input  wire        clk,
    input  wire        en,
    ssbus_if.slave     ssbus,
    input  wire [63:0] q
);

reg [2:0] pend = 3'd0;   // clocks into the read (saturating at LAT)

always_ff @(posedge clk) begin
    ssbus.ack <= 1'b0;
    if ( en ) ssbus.setup(IDX, COUNT, WIDTH);
    if ( en && ssbus.access(IDX) && ssbus.read ) begin
        if ( pend != 3'(LAT) ) pend <= pend + 3'd1;
        if ( pend == 3'(LAT) || LAT == 0 ) ssbus.read_response(IDX, q);
    end else begin
        pend <= 3'd0;
    end
    if ( en && ssbus.access(IDX) && ssbus.write ) ssbus.write_ack(IDX);
end

endmodule
