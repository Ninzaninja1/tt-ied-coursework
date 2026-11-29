// =============================================================================
//  Configuration stream (one byte per clock after reset is released):
//    byte 0 = {slot3_sel[1:0], slot2_sel[2:0], slot1_sel[2:0]}
//    byte 1 = {pos2[1:0], pos1[4:0], slot3_sel[2]}
//    byte 2 = {pos3[4:0], pos2[4:2]}
//    byte 3  = plug cable 1, letter A   (uio_in[4:0], upper 3 bits ignored)
//    byte 4  = plug cable 1, letter B
//    byte 5  = plug cable 2, letter A
//    byte 6  = plug cable 2, letter B
//      ...
//    byte 11 = plug cable 5, letter A
//    byte 12 = plug cable 5, letter B
//
//  slot1 = right (fast) rotor
//
//  Plugboard: up to 5 cables, each swaps two letters (A<->B and B<->A).
//  All 10 plug bytes must always be sent. To leave a cable unused, send a
//  letter code >= 26 (e.g. 31) for either end of it.
// =============================================================================

module tt_um_ninzaninja1_ied_coursework (
    input  wire [7:0] ui_in,
    input  wire [7:0] uio_in,
    input  wire       clk,
    input  wire       rst_n,
    input  wire       ena,
    output wire [7:0] uo_out,
    output wire [7:0] uio_oe,
    output wire [7:0] uio_out
);

    localparam [1:0] IDLE = 2'd0, ROT = 2'd1;

    reg [4:0] in;
    reg       stb1, stb2;

    always @(posedge clk) begin
        if (!rst_n) begin
            in   <= 5'd0;
            stb1 <= 1'b0;
            stb2 <= 1'b0;
        end else begin
            in   <= ui_in[4:0];
            stb1 <= ui_in[7];
            stb2 <= stb1;
        end
    end

    wire trig      = stb1 & ~stb2; // rising edge of strobe
    wire letter_ok = (in < 5'd26);

    // ------------------------------------------------------------------
    // Config state
    // ------------------------------------------------------------------

    // Plugboard lookup table: 26 entries of 5 bits (identity on reset)
    reg [4:0] plug_map [0:25];
    reg [4:0] pending_a;

    reg [4:0] config_counter; // 0..12
    reg       config_loaded;

    // 000 = I ; 001 = II ; 010 = III ; 011 = IV ; 100 = V Rotor selection
    // VI, VII and VIII are invalid and are mapped to rotor I at load time.
    reg [2:0] slot1_sel, slot2_sel, slot3_sel;

    reg [4:0] pos1, pos2, pos3; // rotor offsets

    // set if any rotor select (>= 5) was invalid during config; shown on uo_out[5]
    reg config_error;

    reg [1:0] state; // either IDLE or ROT

    // ------------------------------------------------------------------
    // LUTS
    // ------------------------------------------------------------------
    `include "rotor_luts.vh"

    // ------------------------------------------------------------------
    // Rotor stepping
    // ------------------------------------------------------------------
    wire notch1 = (pos1 == notch_of(slot1_sel));
    wire notch2 = (pos2 == notch_of(slot2_sel));

    wire [4:0] pos1_inc = (pos1 == 5'd25) ? 5'd0 : (pos1 + 5'd1);
    wire [4:0] pos2_inc = (pos2 == 5'd25) ? 5'd0 : (pos2 + 5'd1);
    wire [4:0] pos3_inc = (pos3 == 5'd25) ? 5'd0 : (pos3 + 5'd1);

    wire go = trig & ena & config_loaded & (state == IDLE);

    wire [2:0] slot3_next = {uio_in[0], slot3_sel[1:0]};
    wire [4:0] pos2_next  = {uio_in[2:0], pos2[1:0]};
    wire       write_pair = (!config_loaded) && (config_counter >= 5'd4) &&
                            (config_counter <= 5'd12) && (!config_counter[0]) &&
                            (pending_a < 5'd26) && (uio_in[4:0] < 5'd26);

    // ------------------------------------------------------------------
    // Config counter & pending_a
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            config_counter <= 5'd0;
            config_loaded  <= 1'b0;
            pending_a      <= 5'd0;
        end else if (!config_loaded) begin
            if ((config_counter >= 5'd3) && (config_counter <= 5'd11) && config_counter[0])
                pending_a <= uio_in[4:0];

            if (config_counter == 5'd12)
                config_loaded <= 1'b1;
            else
                config_counter <= config_counter + 5'd1;
        end
    end

    // ------------------------------------------------------------------
    // Plugboard 26-entry map (per-letter flip-flops for clean synthesis)
    // ------------------------------------------------------------------
    genvar idx;
    generate
        for (idx = 0; idx < 26; idx = idx + 1) begin : gen_plug_map
            always @(posedge clk) begin
                if (!rst_n) begin
                    plug_map[idx] <= idx[4:0];
                end else if (write_pair) begin
                    if (pending_a == idx[4:0])
                        plug_map[idx] <= uio_in[4:0];
                    else if (uio_in[4:0] == idx[4:0])
                        plug_map[idx] <= pending_a;
                end
            end
        end
    endgenerate

    // ------------------------------------------------------------------
    // Config load (rotor selects, positions) + rotor stepping
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            slot1_sel <= 3'd0;
            slot2_sel <= 3'd0;
            slot3_sel <= 3'd0;
            pos1      <= 5'd0;
            pos2      <= 5'd0;
            pos3      <= 5'd0;
        end else if (!config_loaded) begin
            case (config_counter)
                5'd0: begin
                    slot1_sel <= (uio_in[2:0] < 3'd5) ? uio_in[2:0] : 3'd0;
                    slot2_sel <= (uio_in[5:3] < 3'd5) ? uio_in[5:3] : 3'd0;
                    slot3_sel <= {1'b0, uio_in[7:6]};
                end
                5'd1: begin
                    pos1      <= (uio_in[5:1] < 5'd26) ? uio_in[5:1] : 5'd0;
                    pos2      <= {3'd0, uio_in[7:6]};
                    slot3_sel <= (slot3_next < 3'd5) ? slot3_next : 3'd0;
                end
                5'd2: begin
                    pos3 <= (uio_in[7:3] < 5'd26) ? uio_in[7:3] : 5'd0;
                    pos2 <= (pos2_next < 5'd26)  ? pos2_next  : 5'd0;
                end
                default: begin
                    slot1_sel <= slot1_sel;
                    slot2_sel <= slot2_sel;
                    slot3_sel <= slot3_sel;
                    pos1      <= pos1;
                    pos2      <= pos2;
                    pos3      <= pos3;
                end
            endcase
        end else if (go && letter_ok) begin
            pos1 <= pos1_inc;
            if (notch1 || notch2)
                pos2 <= pos2_inc; // double step
            if (notch2)
                pos3 <= pos3_inc;
        end
    end

    // ------------------------------------------------------------------
    // Check the inputs for rotor select
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            config_error <= 1'b0;
        end else if (!config_loaded) begin
            case (config_counter)
                5'd0: begin
                    if ((uio_in[2:0] >= 3'd5) || (uio_in[5:3] >= 3'd5))
                        config_error <= 1'b1;
                end
                5'd1: begin
                    if (slot3_next >= 3'd5)
                        config_error <= 1'b1;
                end
                default: config_error <= config_error;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // Modulo add & sub (to cap letters between 0-25)
    // ------------------------------------------------------------------
    function [4:0] mod26_add;
        input [4:0] a;
        input [4:0] b;
        reg [5:0] s;
        begin
            s = {1'b0, a} + {1'b0, b};
            mod26_add = (s >= 6'd26) ? (s[4:0] - 5'd26) : s[4:0];
        end
    endfunction

    function [4:0] mod26_sub;
        input [4:0] a;
        input [4:0] b;
        reg [5:0] d;
        begin
            d = {1'b0, a} + 6'd26 - {1'b0, b};
            mod26_sub = (d >= 6'd26) ? (d[4:0] - 5'd26) : d[4:0];
        end
    endfunction

    // ------------------------------------------------------------------
    // Stages of machine
    // ------------------------------------------------------------------
    reg [4:0] mid;
    reg [2:0] cnt;
    reg [4:0] result;
    reg       valid;

    reg [1:0] curr_segment;     // 2'd0 forward, 2'd1 reflector, 2'd2 inverse
    reg [2:0] curr_rotor_slot;
    reg [4:0] curr_pos;

    always @(*) begin
        curr_segment    = 2'd0;
        curr_rotor_slot = slot1_sel;
        curr_pos        = pos1;

        case (cnt)
            3'd0: begin
                curr_segment    = 2'd0;
                curr_rotor_slot = slot1_sel;
                curr_pos        = pos1;
            end
            3'd1: begin
                curr_segment    = 2'd0;
                curr_rotor_slot = slot2_sel;
                curr_pos        = pos2;
            end
            3'd2: begin
                curr_segment    = 2'd0;
                curr_rotor_slot = slot3_sel;
                curr_pos        = pos3;
            end
            3'd3: begin
                curr_segment    = 2'd1;
                curr_rotor_slot = 3'b000;
                curr_pos        = 5'd0;
            end
            3'd4: begin
                curr_segment    = 2'd2;
                curr_rotor_slot = slot3_sel;
                curr_pos        = pos3;
            end
            3'd5: begin
                curr_segment    = 2'd2;
                curr_rotor_slot = slot2_sel;
                curr_pos        = pos2;
            end
            3'd6: begin
                curr_segment    = 2'd2;
                curr_rotor_slot = slot1_sel;
                curr_pos        = pos1;
            end
            default: begin
                curr_segment    = 2'd0;
                curr_rotor_slot = slot1_sel;
                curr_pos        = pos1;
            end
        endcase
    end

    // ------------------------------------------------------------------
    // Rotor datapath (one stage per clock; inactive LUT inputs gated to 0)
    // ------------------------------------------------------------------
    wire [4:0] shifted   = mod26_add(mid, curr_pos);
    wire [4:0] fwd_in    = (curr_segment == 2'd0) ? shifted : 5'd0;
    wire [4:0] inv_in    = (curr_segment == 2'd2) ? shifted : 5'd0;
    wire [4:0] refl_in   = (curr_segment == 2'd1) ? mid     : 5'd0;

    wire [4:0] fwd_out   = apply_rotor(curr_rotor_slot, fwd_in);
    wire [4:0] inv_out   = apply_rotor_inv(curr_rotor_slot, inv_in);
    wire [4:0] refl_out  = apply_reflector(refl_in);

    wire [4:0] rotor_raw = (curr_segment == 2'd2) ? inv_out : fwd_out;
    wire [4:0] unshifted = mod26_sub(rotor_raw, curr_pos);
    wire [4:0] stage_out = (curr_segment == 2'd1) ? refl_out : unshifted;

    // ------------------------------------------------------------------
    // Plugboard: direct 26-entry lookup
    // IDLE        in -> plugboard -> mid
    // ROT(final)  mid -> plugboard -> result
    // ------------------------------------------------------------------
    wire [4:0] plug_x = (state == IDLE) ? in : mid;
    wire [4:0] plug_y = (plug_x < 5'd26) ? plug_map[plug_x] : plug_x;

    // ------------------------------------------------------------------
    // Machine state
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            state  <= IDLE;
            cnt    <= 3'd0;
            result <= 5'd0;
            valid  <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    if (go) begin
                        if (letter_ok) begin
                            valid <= 1'b0;
                            cnt   <= 3'd0;
                            state <= ROT;
                        end else begin
                            result <= in;
                            valid  <= 1'b1;
                        end
                    end
                end
                ROT: begin
                    if (cnt == 3'd7) begin
                        cnt    <= 3'd0;
                        result <= plug_y;
                        valid  <= 1'b1;
                        state  <= IDLE;
                    end else begin
                        cnt <= cnt + 3'd1;
                    end
                end
                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            mid <= 5'd0;
        end else if (state == IDLE) begin
            mid <= plug_y;
        end else if (state == ROT) begin
            mid <= stage_out;
        end
    end

    // ------------------------------------------------------------------
    // Outputs
    // ------------------------------------------------------------------
    assign uo_out  = {valid, 1'b0, config_error, result};
    assign uio_oe  = 8'd0;
    assign uio_out = 8'd0;

    // Unused inputs
    wire _unused_ui  = ^ui_in[6:5];
    wire _unused_uio = ^uio_in[7:5];

endmodule