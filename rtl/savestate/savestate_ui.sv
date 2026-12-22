// TaitoF2 9438df98 rtl/savestate_ui.sv, patched for Toaplan1 (rtl/core_updates.md, Save states):
// - F1 / Alt+F1 restore / save the selected slot (were slot 1 only, and moved the selection there), Alt+F1 with the
//   OSD save's autoincrement; the top level passes only F1 and Alt here (F2 and F3 are Test and Reset)
// - busy: while a save or load is pending or running, a request starts nothing, moves no slot and shows info 16
// - autoincrement: the save goes to the next slot (request_slot), as before, but the selection moves there only when the
//   core reports the slot written (save_ok); a cancelled or failed save leaves the selection where it was
module savestate_ui #(parameter INFO_TIMEOUT_BITS)
(
    input            clk,
    input     [10:0] ps2_key,
    input            allow_ss,
    input            busy,
    input            save_ok,
    input            joySS   ,
    input            joyRight,
    input            joyLeft ,
    input            joyDown ,
    input            joyUp   ,
    input            joyStart,
    input            joyRewind,
    input            rewindEnable,
    input      [1:0] status_slot,
    input            autoincslot,
    input      [1:0] OSD_saveload,
    output reg       ss_save,
    output reg       ss_load,
    output reg       ss_info_req,
    output reg [7:0] ss_info,
    output reg       statusUpdate,
    output     [1:0] selected_slot,
    output reg [1:0] request_slot = 2'd0   // slot of this clock's ss_save / ss_load
);

reg [1:0] ss_base = 0;

reg lastRight  = 1'b0;
reg lastLeft   = 1'b0;
reg lastDown   = 1'b0;
reg lastUp     = 1'b0;

reg [(INFO_TIMEOUT_BITS-1):0] InfoWaitcnt = 0;

reg        slotswitched   = 1'b0;
reg [1:0]  lastOSDsetting = 2'b0;
reg        refused        = 1'b0;
reg        inc_pend       = 1'b0;   // the last save advances the selection to inc_slot once written
reg  [1:0] inc_slot       = 2'b0;

assign selected_slot = ss_base;

wire pressed = ps2_key[9];

always @(posedge clk) begin
    reg old_state;
    reg alt = 0;
    reg [1:0] old_st;
    reg sv, ld;   // this clock's save and load requests (keyboard, pad, OSD)

    old_state <= ps2_key[10];

    lastRight <= joyRight;
    lastLeft  <= joyLeft;
    lastDown  <= joyDown;
    lastUp    <= joyUp;

    slotswitched <= 1'b0;
    refused      <= 1'b0;

    ss_save      <= 1'b0;
    ss_load      <= 1'b0;
    ss_info_req  <= 1'b0;
    statusUpdate <= 1'b0;

    sv = 1'b0;
    ld = 1'b0;

    if(allow_ss) begin

        // keyboard: F1 restores, Alt+F1 saves, the selected slot
        if(old_state != ps2_key[10]) begin
            case(ps2_key[7:0])
                'h11: alt <= pressed;
                'h05: begin sv = pressed & alt; ld = pressed & ~alt; end // F1
            endcase
        end

        // autoincrement: the selection follows a written save (before the OSD and pad, so they win on the same clock)
        if (save_ok && inc_pend) begin
            ss_base      <= inc_slot;
            statusUpdate <= 1'b1;
            inc_pend     <= 1'b0;
        end

        lastOSDsetting <= status_slot;
        if (lastOSDsetting != status_slot) begin
            ss_base      <= status_slot;
            statusUpdate <= 1'b1;
        end

        // gamepad
        if (joySS) begin
            // timeout with no button pressed -> help text
            InfoWaitcnt <= InfoWaitcnt + 1'b1;
            if (InfoWaitcnt[(INFO_TIMEOUT_BITS-1)]) begin
                ss_info     <= 7'd1;
                ss_info_req <= 1'b1;
                InfoWaitcnt <= 25'b0;
            end
            // switch slot
            if (joyRight & ~lastRight & ss_base < 3) begin
                ss_base      <= ss_base + 1'd1;
                statusUpdate <= 1'b1;
                slotswitched <= 1'b1;
                InfoWaitcnt  <= 25'b0;
            end
            if (joyLeft & ~lastLeft & ss_base > 0) begin
                ss_base      <= ss_base - 1'd1;
                statusUpdate <= 1'b1;
                slotswitched <= 1'b1;
                InfoWaitcnt  <= 25'b0;
            end
            // save
            if (joyDown & ~lastDown) begin
                sv          = 1'b1;
                InfoWaitcnt <= 25'b0;
            end
            // load
            if (joyUp & ~lastUp) begin
                ld          = 1'b1;
                InfoWaitcnt <= 25'b0;
            end
        end else begin
            InfoWaitcnt <= 25'b0;
        end

        // OSD
        old_st <= OSD_saveload;
        if(~old_st[0] && OSD_saveload[0]) sv = 1'b1;
        if(~old_st[1] && OSD_saveload[1]) ld = 1'b1;

        // a request while busy starts nothing; with autoincrement on a save goes to the next slot (TaitoF2's order)
        if (busy) begin
            refused <= sv | ld;
        end else begin
            ss_save      <= sv;
            ss_load      <= ld & ~sv;
            request_slot <= ( sv && autoincslot ) ? ss_base + 1'd1 : ss_base;
            if (sv) begin
                inc_pend <= autoincslot;
                inc_slot <= ss_base + 1'd1;
            end
        end

        // infotexts
        if (slotswitched) begin
            ss_info     <= 7'd2 + ss_base;
            ss_info_req <= 1'b1;
        end

        if(ss_load | ss_save) begin
            ss_info     <= 7'd6 + {request_slot, ss_load};
            ss_info_req <= 1'b1;
        end

        if (refused) begin
            ss_info     <= 7'd16;
            ss_info_req <= 1'b1;
        end

        // rewind info
        if (rewindEnable & joyRewind) begin
            ss_info_req <= 1'b1;
            ss_info     <= 7'd14;
        end

    end
end

endmodule
