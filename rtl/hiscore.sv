// hiscore: Phase 7.2 high scores (PHASE7_HISCORE_DESIGN.md, credits in files.qip); work RAM port B only, no CPU pause

module hiscore #(
    parameter [15:0] CFG_IDX = 16'd3,
    parameter [15:0] NVM_IDX = 16'd4
)
(
    input  wire        clk,
    input  wire        reset,              // core reset: re-arms the restore for the next boot

    // hps_io
    input  wire        ioctl_download,
    input  wire        ioctl_upload,
    input  wire        ioctl_wr,
    input  wire [26:0] ioctl_addr,
    input  wire  [7:0] ioctl_dout,
    input  wire [15:0] ioctl_index,
    output wire  [7:0] ioctl_din,
    output reg         upload_req = 1'b0,

    // OSD
    input  wire        osd_open,           // OSD_STATUS
    input  wire        autosave,           // status 50
    input  wire        save_now,           // status 51 (trigger)
    output wire        configured,         // a valid config was loaded (menu items shown)

    input  wire        vbl,

    // work RAM port B is used only while all of these allow it
    input  wire        ss_ok,              // t1_ss idle or waiting at its safe point
    input  wire        dsp_ok,             // board 8: the DSP is not in a command; 1 on boards 0-7
    input  wire [13:0] a_word,             // port A word address
    input  wire        a_use,              // port A samples a_word at the end of this clock

    // writes to work RAM by the game (port A, not the save stream) and by the board-8 DSP (port B)
    input  wire        w_h,                // D15:8 (even byte)
    input  wire        w_l,                // D7:0 (odd byte)
    input  wire [13:0] w_a,
    input  wire        d_we,               // DSP, both bytes
    input  wire [13:0] d_a,

    // work RAM port B
    output wire        own,
    output wire [13:0] b_a,
    output wire        b_we_h,
    output wire        b_we_l,
    output wire  [7:0] b_d,
    input  wire  [7:0] q_h,
    input  wire  [7:0] q_l,
    output wire        busy,               // to t1_ss: a burst runs or starts this clock

    // save states (t1_ss chunk 0): {table seen this boot, table settled, freshness flags}
    output wire [17:0] st,
    input  wire        st_ld,
    input  wire [17:0] st_v
);

// ---------------------------------------------------------------- config (index 3)
reg  [14:0] t_a [0:15];                 // first byte of each line (68000 address bits 14:0)
reg  [14:0] t_e [0:15];                 // last byte
reg   [9:0] t_m [0:15];                 // length - 1
reg  [10:0] t_len [0:15];               // length as sent (low 11 bits)
reg  [15:0] t_ov = 16'd0;               // length over 2047
reg   [7:0] t_f [0:15];                 // first-byte value
reg   [7:0] t_z [0:15];                 // last-byte value
reg  [14:0] w_ad [0:15];                // freshness witnesses: the non-zero check bytes
reg  [15:0] w_m = 16'd0;                // witness in use
reg   [4:0] w_n = 5'd0;
reg   [4:0] c_n = 5'd0;                 // lines
reg   [7:0] c_cnt = 8'd0;               // config bytes received
reg  [10:0] c_sum = 11'd0;              // image size
reg  [14:0] c_lo = 15'd0, c_hi = 15'd0; // bounding range of all lines
reg         cfg_ok = 1'b0, cfg_bad = 1'b0;
reg         fz_run = 1'b0;              // finalise pass after the download
reg   [4:0] fz_i = 5'd0;

// ---------------------------------------------------------------- session (survives a core reset)
reg         bank = 1'b0;                // buffer bank holding the current image
reg  [10:0] n4 = 11'd0;                 // index-4 bytes received
reg         nz4 = 1'b0, dl4 = 1'b0;     // a non-zero byte; download complete
reg         up_ok = 1'b0;               // Main has written a file from this buffer
reg         cap_ok = 1'b0;              // a complete capture is in the buffer
reg         dirty = 1'b0;               // the buffer differs from what Main last loaded or saved
wire        fp = cfg_ok && ( ( dl4 && n4 == c_sum && nz4 ) || up_ok );   // a score file stands behind the buffer
wire        buf_ok = fp || cap_ok;

// ---------------------------------------------------------------- per boot: cleared by reset, kept in save states
reg         init_seen = 1'b0;           // the game's table passed the check in this boot
reg         settled = 1'b0;             // the RAM table is valid: restored, or the game's own with no file
reg  [15:0] wit = 16'd0;                // witness written since reset

// ---------------------------------------------------------------- HPS edges
reg         dl_l = 1'b0, up_l = 1'b0, rst_l = 1'b0, osd_l = 1'b0, sv_l = 1'b0, vbl_l = 1'b0;
reg  [15:0] idx_l = 16'd0;
wire        dl_go  = ioctl_download && !dl_l;
wire        dl_end = !ioctl_download && dl_l;
wire        vrise  = vbl && !vbl_l;

// ---------------------------------------------------------------- buffer: 2 banks of 1 KB, port A HPS, port B the sequencer
wire [10:0] pa_a  = { bank, ioctl_addr[9:0] };
wire        pa_we = ioctl_download && ioctl_wr && ioctl_index == NVM_IDX && ioctl_addr < 27'd1024;
wire  [7:0] pa_q;
reg  [10:0] pb_a;
reg   [7:0] pb_d;
reg         pb_we;
wire  [7:0] pb_q;

dual_port_ram #(.LEN(2048), .DATA_WIDTH(8)) buffer (
    .clock_a   ( clk ),
    .address_a ( pa_a ),
    .data_a    ( ioctl_dout ),
    .wren_a    ( pa_we ),
    .q_a       ( pa_q ),
    .clock_b   ( clk ),
    .address_b ( pb_a ),
    .data_b    ( pb_d ),
    .wren_b    ( pb_we ),
    .q_b       ( pb_q )
);

assign ioctl_din  = ( ioctl_index == NVM_IDX ) ? pa_q : 8'd0;
assign configured = cfg_ok;

// ---------------------------------------------------------------- write taps, one register stage
reg         tw_v = 1'b0, tw_h = 1'b0, tw_l = 1'b0, td_v = 1'b0;
reg  [13:0] tw_a = 14'd0, td_a = 14'd0;
reg         tw_in;                      // a game write to a word of one of the lines (not merely between them)
integer     n;
always @(*) begin
    tw_in = 1'b0;
    for ( n = 0; n < 16; n = n + 1 )
        if ( n < c_n && tw_a >= t_a[n][14:1] && tw_a <= t_e[n][14:1] ) tw_in = tw_v;
end
reg  [15:0] w_hit;
integer     k;
always @(*) begin
    for ( k = 0; k < 16; k = k + 1 )
        w_hit[k] = w_m[k] && ( ( tw_v && tw_a == w_ad[k][14:1] && ( w_ad[k][0] ? tw_l : tw_h ) ) ||
                               ( td_v && td_a == w_ad[k][14:1] ) );
end
wire        wit_all = ( wit | ~w_m ) == 16'hFFFF;

// ---------------------------------------------------------------- sequencer
localparam [2:0] S_IDLE = 3'd0, S_CHK = 3'd1, S_INJ0 = 3'd2, S_INJ = 3'd3, S_CAPA = 3'd4, S_CAPB = 3'd5;
reg   [2:0] s = S_IDLE;
reg   [3:0] ln = 4'd0;                  // line
reg  [14:0] ca = 15'd0;                 // byte address
reg   [9:0] rem = 10'd0;                // bytes after this one in the line
reg   [9:0] bi = 10'd0;                 // image index
reg         ph = 1'b0, ck_v = 1'b0, ck_lane = 1'b0, ck_fail = 1'b0, ck_end = 1'b0;
reg   [7:0] ck_e = 8'd0;
reg  [15:0] sk [0:7];                   // injection skip list: {word, D15:8, D7:0} written by the game in the burst
reg   [3:0] sk_n = 4'd0;
reg         sk_ovf = 1'b0;              // (debug) a burst stopped on a full skip list
reg         sk_x = 1'b0;                // this burst's skip list overflowed
reg   [1:0] inj_n = 2'd0;               // restores this boot that stopped on a full skip list (retried, at most 3)
reg         torn = 1'b0, diff = 1'b0, cap_lane = 1'b0;
reg   [1:0] tries = 2'd0;
reg         cq = 1'b0, cq_rst = 1'b0, cq_def = 1'b0, cq_a = 1'b0, cq_s = 1'b0;   // capture requests
reg   [3:0] up_n = 4'd0;
reg         as_hold = 1'b0;             // a save state was restored: no OSD-open or reset capture until the next reset ends

wire        go   = cfg_ok && ss_ok && dsp_ok && !ioctl_download && !ioctl_upload;
wire        blk  = a_use && a_word == ca[14:1];         // collision: port A uses this word now
wire        last = ln + 4'd1 == c_n[3:0] || c_n == 5'd16 && ln == 4'd15;
wire  [3:0] ln1  = ln + 4'd1;
reg         sk_hit;
integer     j;
always @(*) begin
    sk_hit = tw_v && tw_a == ca[14:1] && ( ca[0] ? tw_l : tw_h );
    for ( j = 0; j < 8; j = j + 1 )
        if ( j < sk_n && sk[j][15:2] == ca[14:1] && ( ca[0] ? sk[j][0] : sk[j][1] ) ) sk_hit = 1'b1;
end
reg         sk_dup;                     // the tapped word already has an entry: its lanes are added there
reg   [2:0] sk_di;
integer     i;
always @(*) begin
    sk_dup = 1'b0; sk_di = 3'd0;
    for ( i = 0; i < 8; i = i + 1 )
        if ( i < sk_n && sk[i][15:2] == tw_a ) begin sk_dup = 1'b1; sk_di = 3'(i); end
end
wire        st_chk = !reset && vrise && !init_seen && wit_all;
wire        st_inj = !reset && vrise && init_seen && !settled && fp && inj_n != 2'd3;
wire        st_cap = cq && ( cq_rst ? reset : settled && !reset );
wire        start  = s == S_IDLE && go && ( st_chk || st_inj || st_cap );
wire  [7:0] cap_q  = cap_lane ? q_l : q_h;

assign own    = s != S_IDLE && go;
assign busy   = s != S_IDLE || start;
assign b_a    = ca[14:1];
assign b_d    = pb_q;
wire   inj_wr = own && s == S_INJ && !blk && !sk_hit;
assign b_we_h = inj_wr && !ca[0];
assign b_we_l = inj_wr &&  ca[0];
assign st     = { init_seen, settled, wit };

always @(*) begin
    pb_we = 1'b0;
    pb_d  = cap_q;
    case ( s )
    S_INJ:   pb_a = { bank, ( own && !blk ) ? bi + 10'd1 : bi };
    S_CAPB:  begin pb_a = { ~bank, bi }; pb_we = own; end
    S_CAPA:  pb_a = { bank, bi };
    default: pb_a = { bank, 10'd0 };
    endcase
end

// request done: Save uploads a valid buffer, autosave a changed one
task cap_end(input reg dy);
    begin
        cq <= 1'b0; cq_rst <= 1'b0; cq_def <= 1'b0; cq_a <= 1'b0; cq_s <= 1'b0;
        if ( ( cq_s && ( buf_ok || cap_ok ) ) || ( cq_a && autosave && dy ) ) begin upload_req <= 1'b1; up_n <= 4'd15; end
    end
endtask

always @(posedge clk) begin
    dl_l <= ioctl_download; up_l <= ioctl_upload; rst_l <= reset; osd_l <= osd_open; sv_l <= save_now; vbl_l <= vbl;
    if ( ioctl_download || ioctl_upload ) idx_l <= ioctl_index;
    tw_v <= ss_ok && ( w_h || w_l ); tw_h <= w_h; tw_l <= w_l; tw_a <= w_a;
    td_v <= ss_ok && d_we; td_a <= d_a;
    if ( up_n != 4'd0 ) up_n <= up_n - 4'd1; else upload_req <= 1'b0;

    // a new MRA (ROM or config download): forget the old config and file
    if ( dl_go && ( ioctl_index == 16'd0 || ioctl_index == CFG_IDX ) ) begin
        cfg_ok <= 1'b0; cfg_bad <= 1'b0; c_cnt <= 8'd0; t_ov <= 16'd0; fz_run <= 1'b0;
        dl4 <= 1'b0; up_ok <= 1'b0; cap_ok <= 1'b0; dirty <= 1'b0; n4 <= 11'd0; nz4 <= 1'b0;
    end
    if ( ioctl_download && ioctl_wr && ioctl_index == CFG_IDX ) begin
        if ( c_cnt != 8'hFF ) c_cnt <= c_cnt + 8'd1;
        if ( ioctl_addr >= 27'd144 ) cfg_bad <= 1'b1;
        else if ( ioctl_addr == 27'd15 && ioctl_dout != 8'd0 ) cfg_bad <= 1'b1;   // CHANGEMASK not supported
        else if ( ioctl_addr >= 27'd16 ) begin
            case ( ioctl_addr[2:0] )   // (addr - 16) mod 8
            3'd2: t_a[ioctl_addr[6:3] - 4'd2][14:8] <= ioctl_dout[6:0];
            3'd3: t_a[ioctl_addr[6:3] - 4'd2][7:0]  <= ioctl_dout;
            3'd4: begin t_len[ioctl_addr[6:3] - 4'd2][10:8] <= ioctl_dout[2:0]; t_ov[ioctl_addr[6:3] - 4'd2] <= ioctl_dout[7:3] != 5'd0; end
            3'd5: t_len[ioctl_addr[6:3] - 4'd2][7:0] <= ioctl_dout;
            3'd6: t_f[ioctl_addr[6:3] - 4'd2] <= ioctl_dout;
            3'd7: t_z[ioctl_addr[6:3] - 4'd2] <= ioctl_dout;
            default: ;
            endcase
        end
    end
    if ( dl_end && idx_l == CFG_IDX ) begin
        fz_run <= 1'b1; fz_i <= 5'd0; c_sum <= 11'd0; w_n <= 5'd0; w_m <= 16'd0; c_lo <= 15'h7FFF; c_hi <= 15'd0;
        c_n <= 5'( ( c_cnt - 8'd16 ) >> 3 );
        if ( c_cnt < 8'd24 || c_cnt > 8'd144 || c_cnt[2:0] != 3'd0 ) cfg_bad <= 1'b1;
    end
    // finalise: one line a clock, then the checks
    if ( fz_run ) begin
        if ( fz_i == 5'd16 ) begin
            fz_run <= 1'b0;
            cfg_ok <= !cfg_bad && c_sum != 11'd0 && c_sum <= 11'd1024;
        end else begin
            fz_i <= fz_i + 5'd1;
            if ( fz_i < c_n ) begin : fz
                reg [15:0] e; reg [10:0] ln_; reg ae, ee;
                ln_ = t_len[fz_i[3:0]];
                e   = { 1'b0, t_a[fz_i[3:0]] } + { 5'd0, ln_ } - 16'd1;
                if ( t_ov[fz_i[3:0]] || ln_ == 11'd0 || ln_ > 11'd1024 || e > 16'h7FFF ) cfg_bad <= 1'b1;
                t_e[fz_i[3:0]] <= e[14:0];
                t_m[fz_i[3:0]] <= 10'( ln_ - 11'd1 );
                c_sum <= ( { 1'b0, c_sum } + { 1'b0, ln_ } > 12'd1024 ) ? 11'd1025 : c_sum + ln_;
                if ( t_a[fz_i[3:0]] < c_lo ) c_lo <= t_a[fz_i[3:0]];
                if ( e[14:0] > c_hi ) c_hi <= e[14:0];
                ae = t_f[fz_i[3:0]] != 8'd0;
                ee = t_z[fz_i[3:0]] != 8'd0 && ( e[14:0] != t_a[fz_i[3:0]] || !ae );
                if ( w_n + { 4'd0, ae } + { 4'd0, ee } > 5'd16 ) cfg_bad <= 1'b1;
                else begin
                    if ( ae ) begin w_ad[w_n[3:0]] <= t_a[fz_i[3:0]]; w_m[w_n[3:0]] <= 1'b1; end
                    if ( ee ) begin w_ad[w_n[3:0] + { 3'd0, ae }] <= e[14:0]; w_m[w_n[3:0] + { 3'd0, ae }] <= 1'b1; end
                    w_n <= w_n + { 4'd0, ae } + { 4'd0, ee };
                end
            end
        end
    end

    // scores (index 4): length and non-zero checks
    if ( dl_go && ioctl_index == NVM_IDX ) begin n4 <= 11'd0; nz4 <= 1'b0; dl4 <= 1'b0; end
    if ( pa_we ) begin
        if ( n4 != 11'h7FF ) n4 <= n4 + 11'd1;
        if ( ioctl_dout != 8'd0 ) nz4 <= 1'b1;
    end
    if ( ioctl_download && ioctl_wr && ioctl_index == NVM_IDX && ioctl_addr >= 27'd1024 && n4 != 11'h7FF ) n4 <= n4 + 11'd1;
    if ( dl_end && idx_l == NVM_IDX ) dl4 <= 1'b1;
    if ( !ioctl_upload && up_l && idx_l == NVM_IDX ) begin
        dirty <= 1'b0;
        if ( buf_ok ) up_ok <= 1'b1;
    end

    // capture requests. After a save-state restore (st_ld) the table in RAM can be older than the buffer (the scores file): the
    // OSD-open capture (autosave) and the reset capture wait until the next reset has ended, and one still queued is dropped,
    // so neither carries it into the file or the next boot; Save Scores still captures and uploads it
    if ( st_ld ) as_hold <= 1'b1;
    else if ( !reset && rst_l ) as_hold <= 1'b0;
    if ( osd_open && !osd_l && !as_hold ) begin cq <= 1'b1; cq_a <= 1'b1; end
    if ( save_now && !sv_l ) begin cq <= 1'b1; cq_s <= 1'b1; end
    if ( reset && !rst_l && settled && !as_hold ) begin cq <= 1'b1; cq_rst <= 1'b1; end   // capture while the CPUs are in reset
    if ( st_ld ) begin cq_a <= 1'b0; cq_rst <= 1'b0; cq <= cq_s || cq_def || ( save_now && !sv_l ); end

    // freshness: every witness byte written since reset
    if ( reset ) wit <= 16'd0;
    else if ( st_ld ) wit <= st_v[15:0];
    else wit <= wit | w_hit;
    if ( reset ) begin init_seen <= 1'b0; settled <= 1'b0; inj_n <= 2'd0; end
    else if ( st_ld ) begin init_seen <= st_v[17]; settled <= st_v[16]; inj_n <= 2'd0; end

    // game writes in the lines' range: the restore skips those bytes
    if ( ( s == S_CHK || s == S_INJ0 || s == S_INJ ) && tw_in ) begin
        if ( sk_dup ) sk[sk_di][1:0] <= sk[sk_di][1:0] | { tw_h, tw_l };
        else if ( sk_n != 4'd8 ) begin sk[sk_n[2:0]] <= { tw_a, tw_h, tw_l }; sk_n <= sk_n + 4'd1; end
        else sk_x <= 1'b1;
    end

    case ( s )
    S_IDLE: begin
        if ( start ) begin
            ln <= 4'd0; ca <= t_a[0]; rem <= t_m[0]; bi <= 10'd0;
            ph <= 1'b0; ck_v <= 1'b0; ck_fail <= 1'b0; ck_end <= 1'b0;
            sk_n <= 4'd0; sk_x <= 1'b0; torn <= 1'b0; diff <= 1'b0; tries <= 2'd0;
            s <= st_chk ? S_CHK : st_inj ? S_INJ0 : S_CAPA;
        end else if ( go && cq && cq_rst && !reset ) begin
            cap_end(1'b0);                       // reset ended before the capture could run: buffer kept
        end else if ( go && cq && !cq_rst && !settled ) begin
            cap_end(dirty);                      // no valid table to copy: the buffer as it is
        end
    end

    // MAME's check: first and last byte of every line, read through port B
    S_CHK: begin
        ck_v <= 1'b0;
        if ( ck_v && ( ck_lane ? q_l : q_h ) != ck_e ) ck_fail <= 1'b1;
        if ( reset || !go ) s <= S_IDLE;
        else if ( !ck_end ) begin
            if ( !blk ) begin
                ck_v <= 1'b1; ck_lane <= ca[0]; ck_e <= ph ? t_z[ln] : t_f[ln];
                if ( !ph ) begin ph <= 1'b1; ca <= t_e[ln]; end
                else if ( last ) begin ck_end <= 1'b1; end
                else begin ph <= 1'b0; ln <= ln1; ca <= t_a[ln1]; end
            end
        end else if ( !ck_v ) begin
            if ( ck_fail ) s <= S_IDLE;
            else begin
                init_seen <= 1'b1;
                ln <= 4'd0; ca <= t_a[0]; rem <= t_m[0]; bi <= 10'd0;
                if ( fp ) s <= S_INJ0;
                else begin settled <= 1'b1; cq <= 1'b1; cq_def <= 1'b1; torn <= 1'b0; diff <= 1'b0; tries <= 2'd0; s <= S_CAPA; end
            end
        end
    end

    // restore: the buffer into RAM, one byte a clock, in dat order
    S_INJ0: begin
        if ( reset || !go ) s <= S_IDLE;
        else s <= S_INJ;                         // buffer byte 0 on its way
    end
    S_INJ: begin
        if ( reset || !go ) s <= S_IDLE;         // retried at the next vblank
        // full skip list: not settled, so no capture can upload this table; restored again from the next vblank
        else if ( sk_x || ( tw_in && !sk_dup && sk_n == 4'd8 ) ) begin sk_ovf <= 1'b1; inj_n <= inj_n + 2'd1; s <= S_IDLE; end
        else if ( !blk ) begin
            bi <= bi + 10'd1;
            if ( rem != 10'd0 ) begin ca <= ca + 15'd1; rem <= rem - 10'd1; end
            else if ( !last ) begin ln <= ln1; ca <= t_a[ln1]; rem <= t_m[ln1]; end
            else begin settled <= 1'b1; s <= S_IDLE; end
        end
    end

    // capture: RAM into the other bank; the bank flips when complete
    S_CAPA: begin
        if ( tw_in ) torn <= 1'b1;
        if ( !go || reset != cq_rst ) s <= S_IDLE;
        else if ( !blk ) begin cap_lane <= ca[0]; s <= S_CAPB; end
    end
    S_CAPB: begin
        if ( tw_in ) torn <= 1'b1;
        if ( !go || reset != cq_rst ) s <= S_IDLE;
        else begin
            if ( cap_q != pb_q ) diff <= 1'b1;
            bi <= bi + 10'd1;
            s <= S_CAPA;
            if ( rem != 10'd0 ) begin ca <= ca + 15'd1; rem <= rem - 10'd1; end
            else if ( !last ) begin ln <= ln1; ca <= t_a[ln1]; rem <= t_m[ln1]; end
            else begin
                ln <= 4'd0; ca <= t_a[0]; rem <= t_m[0]; bi <= 10'd0;
                if ( torn || tw_in ) begin
                    torn <= 1'b0; diff <= 1'b0; tries <= tries + 2'd1;
                    if ( tries == 2'd3 || cq_rst ) begin s <= S_IDLE; cap_end(dirty); end   // a reset capture is never redone
                end else begin
                    s <= S_IDLE;
                    bank <= ~bank; cap_ok <= 1'b1;
                    if ( cq_def ) dirty <= 1'b0; else dirty <= dirty | diff | ( cap_q != pb_q );
                    cap_end( !cq_def && ( dirty | diff | ( cap_q != pb_q ) ) );
                end
            end
        end
    end

    default: s <= S_IDLE;
    endcase
end

endmodule
