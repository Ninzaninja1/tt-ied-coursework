// =============================================================================
//  Configuration stream (one byte per clock after reset is released):
//    byte 0 = {slot3_sel[1:0], slot2_sel[2:0], slot1_sel[2:0]}
//    byte 1 = {pos2[1:0], pos1[4:0], slot3_sel[2]}
//    byte 2 = {pos3[4:0], pos2[4:2]}
//    byte 3 = plug cable 1, letter A   (uio_in[4:0], upper 3 bits ignored)
//    byte 4 = plug cable 1, letter B
//    byte 5 = plug cable 2, letter A
//    byte 6 = plug cable 2, letter B
//
//    config_reg = {pos3[4:0], pos2[4:0], pos1[4:0], slot3_sel[2:0], slot2_sel[2:0], slot1_sel[2:0]}
//    [23:19] pos3 [18:14] pos2 [13:9] pos1 [8:6] slot3_sel [5:3] slot2_sel [2:0] slot1_sel
//
//  slot1 = right (fast) rotor
//
//  Plugboard: each cable swaps two letters (A<->B and B<->A), like the
//  Enigma Steckerbrett. Letters are 0-25 (A-Z). To leave a cable unused send
//  any letter code >= 26 (e.g. 31) for either end of it. Cables must not share
//  a letter; any conflicting cable is ignored.
// =============================================================================

module tt_um_ninzaninja1_ied_coursework (
    input  wire [7:0] ui_in,
    input  wire [7:0] uio_in,
    input  wire clk, rst_n, ena,
    output wire [7:0] uo_out, uio_oe, uio_out
);

    reg [4:0] in;
    reg stb1, stb2;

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

    wire trig = stb1 & ~stb2; // rising edge of strobe
    wire letter_ok = (in < 5'd26);

    // ------------------------------------------------------------------
    // Load config - 7 bytes (3 rotor bytes + 4 plugboard letters)
    // ------------------------------------------------------------------
    reg [23:0] config_reg;
    reg [4:0]  plug1_a, plug1_b; // plugboard cable 1 connects these two letters
    reg [4:0]  plug2_a, plug2_b; // plugboard cable 2 connects these two letters

    reg [2:0] config_counter;
    reg       config_loaded;
    reg       config_done;
    reg       config_error;

    always @(posedge clk) begin
        if (!rst_n) begin
            config_counter <= 3'd0;
            config_loaded  <= 1'b0;
            config_done    <= 1'b0;
        end else begin
            config_done <= 1'b0;
            if (!config_loaded) begin
                // Count 0..6 to capture the seven bytes, then use count 7 to
                // raise config_done one cycle LATER so config_reg is fully written before reading
                if (config_counter == 3'd7) begin
                    config_loaded <= 1'b1;
                    config_done   <= 1'b1;
                end else begin
                    config_counter <= config_counter + 3'd1;
                end
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            config_reg   <= 24'd0;
            plug1_a      <= 5'd31;
            plug1_b      <= 5'd31;
            plug2_a      <= 5'd31;
            plug2_b      <= 5'd31;
            config_error <= 1'b0;
        end else if (!config_loaded) begin
            case (config_counter)
                3'd0: begin
                    config_reg[7:0] <= uio_in;
                    if (uio_in[2:0] >= 3'd5 || uio_in[5:3] >= 3'd5)
                        config_error <= 1'b1;
                end
                3'd1: begin
                    config_reg[15:8] <= uio_in;
                    if ({uio_in[0], config_reg[7:6]} >= 3'd5)
                        config_error <= 1'b1;
                end
                3'd2: config_reg[23:16] <= uio_in;
                // Store the raw 5-bit code, do NOT clamp to 0. swap_pair()
                // disables a cable when either end is >= 26, so an "unused"
                // code must stay >= 26. Clamping it to letter A would turn a
                // half-unused cable (e.g. {31, D}) into a live A-D swap.
                3'd3: plug1_a <= uio_in[4:0];
                3'd4: plug1_b <= uio_in[4:0];
                3'd5: plug2_a <= uio_in[4:0];
                3'd6: plug2_b <= uio_in[4:0];
                default: ;
            endcase
        end
    end

    // 000 = I ; 001 = II ; 010 = III ; 011 = IV ; 100 = V Rotor selection
    // Only selects 0..4 name a real rotor. Selects 5, 6 and 7 are invalid
    // and must fall back to rotor I (select 0), never reach the identity
    // default in apply_rotor/apply_rotor_inv/notch_of.
    wire [2:0] slot1_sel = (config_reg[2:0] < 3'd5) ? config_reg[2:0] : 3'd0;
    wire [2:0] slot2_sel = (config_reg[5:3] < 3'd5) ? config_reg[5:3] : 3'd0;
    wire [2:0] slot3_sel = (config_reg[8:6] < 3'd5) ? config_reg[8:6] : 3'd0;

    // ------------------------------------------------------------------
    // Modulo add & sub (to cap letters between 0-25)
    // ------------------------------------------------------------------
    function [4:0] mod26_add;
        input [4:0] a;
        input [4:0] b;
        reg [5:0] s;
        begin
            s = {1'b0, a} + {1'b0, b};

            if (s > 6'd25)
                mod26_add = s[4:0] - 5'd26;
            else
                mod26_add = s[4:0];
        end
    endfunction

    function [4:0] mod26_sub;
        input [4:0] a;
        input [4:0] b;
        reg [5:0] d;
        begin
            d = {1'b0, a} + 6'd26 - {1'b0, b};

            if (d > 6'd25)
                mod26_sub = d[4:0] - 5'd26;
            else
                mod26_sub = d[4:0];
        end
    endfunction

    // ------------------------------------------------------------------
    // Plugboard (rejects cables that share a letter or self-loop)
    // ------------------------------------------------------------------
    function valid_cable;
        input [4:0] a;
        input [4:0] b;
        begin
            valid_cable = (a < 5'd26) && (b < 5'd26) && (a != b);
        end
    endfunction

    function [4:0] swap_pair;
        input [4:0] x; // letter going through the plugboard
        input [4:0] a; // one end of the cable
        input [4:0] b; // other end of the cable
        begin
            if (!valid_cable(a, b)) // unused or self-loop cable
                swap_pair = x;
            else if (x == a)
                swap_pair = b;
            else if (x == b)
                swap_pair = a;
            else
                swap_pair = x;
        end
    endfunction

    function [4:0] plugboard;
        input [4:0] x;
        input [4:0] p1a, p1b; // cable 1
        input [4:0] p2a, p2b; // cable 2
        reg         p2_shares_letter;
        reg   [4:0] y;
        begin
            p2_shares_letter = valid_cable(p1a, p1b) && valid_cable(p2a, p2b) &&
                               ((p2a == p1a) || (p2a == p1b) || (p2b == p1a) || (p2b == p1b));

            y = swap_pair(x, p1a, p1b); // try cable 1
            if (y != x)
                plugboard = y;          // cable 1 matched
            else if (!p2_shares_letter)
                plugboard = swap_pair(x, p2a, p2b); // cable 2 valid and non-conflicting
            else
                plugboard = x;          // reject conflicting cable 2
        end
    endfunction

    // ------------------------------------------------------------------
    // LUTS
    // ------------------------------------------------------------------
    `include "src/rotor_luts.vh"

    // ------------------------------------------------------------------
    // Stages of machine
    // ------------------------------------------------------------------
    reg [4:0] pos1, pos2, pos3; // rotor offset
    reg [4:0] mid;
    reg [2:0] cnt;
    reg [1:0] state;
    reg [4:0] result;
    reg       valid;

    localparam [1:0] IDLE = 2'd0, ROT = 2'd1;

    reg [1:0] curr_segment; // 2'd0 forward, 2'd1 reflector, 2'd2 inverse
    reg [2:0] curr_sel;     // which rotor slot to use
    reg [4:0] curr_pos;     // rotating after each letter

    always @(*) begin
        curr_segment = 2'd0;
        curr_sel     = slot1_sel;
        curr_pos     = pos1;

        case (cnt) // select stage and params for that stage
            3'd0: begin
                curr_segment = 2'd0;
                curr_sel     = slot1_sel;
                curr_pos     = pos1;
            end

            3'd1: begin
                curr_segment = 2'd0;
                curr_sel     = slot2_sel;
                curr_pos     = pos2;
            end

            3'd2: begin
                curr_segment = 2'd0;
                curr_sel     = slot3_sel;
                curr_pos     = pos3;
            end

            3'd3: begin
                curr_segment = 2'd1;
                curr_sel     = 3'b000;
                curr_pos     = 5'd0;
            end

            3'd4: begin
                curr_segment = 2'd2;
                curr_sel     = slot3_sel;
                curr_pos     = pos3;
            end

            3'd5: begin
                curr_segment = 2'd2;
                curr_sel     = slot2_sel;
                curr_pos     = pos2;
            end

            3'd6: begin
                curr_segment = 2'd2;
                curr_sel     = slot1_sel;
                curr_pos     = pos1;
            end

            default: begin
                curr_segment = 2'd0;
                curr_sel     = slot1_sel;
                curr_pos     = pos1;
            end
        endcase
    end

    // ------------------------------------------------------------------
    // Rotor datapath (one stage per clock)
    // ------------------------------------------------------------------
    wire [4:0] shifted  = mod26_add(mid, curr_pos);
    wire [4:0] fwd_out  = apply_rotor(curr_sel, shifted);
    wire [4:0] inv_out  = apply_rotor_inv(curr_sel, shifted);
    wire [4:0] refl_out = apply_reflector(mid);

    reg [4:0] stage_out;

    always @(*) begin
        case (curr_segment) // 2'd1 = reflector, 2'd2 = inverse rotor, 2'd0 = forward rotor.
            2'd0:    stage_out = mod26_sub(fwd_out, curr_pos);
            2'd1:    stage_out = refl_out;
            2'd2:    stage_out = mod26_sub(inv_out, curr_pos);
            default: stage_out = 5'd0;
        endcase
    end

    // plugboard is at both ends of the machine
    wire [4:0] plug_in  = plugboard(in,        plug1_a, plug1_b, plug2_a, plug2_b);
    wire [4:0] plug_out = plugboard(stage_out, plug1_a, plug1_b, plug2_a, plug2_b);

    // ------------------------------------------------------------------
    // Rotor stepping
    // ------------------------------------------------------------------
    wire notch1 = (pos1 == notch_of(slot1_sel));
    wire notch2 = (pos2 == notch_of(slot2_sel));

    wire [4:0] pos1_inc = (pos1 == 5'd25) ? 5'd0 : pos1 + 5'd1;
    wire [4:0] pos2_inc = (pos2 == 5'd25) ? 5'd0 : pos2 + 5'd1;
    wire [4:0] pos3_inc = (pos3 == 5'd25) ? 5'd0 : pos3 + 5'd1;

    wire go = trig & ena & config_loaded & (state == IDLE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state  <= IDLE;
            cnt    <= 3'd0;
            result <= 5'd0;
            valid  <= 1'b0;
        end else if (config_done) begin
            // Rotor positions are loaded in the block below.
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
                    if (cnt == 3'd6) begin
                        cnt    <= 3'd0;
                        result <= plug_out;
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

    // ------------------------------------------------------------------
    // Rotor positions & pipeline register
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            pos1 <= 5'd0;
            pos2 <= 5'd0;
            pos3 <= 5'd0;
            mid  <= 5'd0;
        end else begin
            if (config_done) begin
                pos1 <= (config_reg[13:9]  < 5'd26) ? config_reg[13:9]  : 5'd0;
                pos2 <= (config_reg[18:14] < 5'd26) ? config_reg[18:14] : 5'd0;
                pos3 <= (config_reg[23:19] < 5'd26) ? config_reg[23:19] : 5'd0;
            end else if (go && letter_ok) begin
                // Step first, then process the current character.
                pos1 <= pos1_inc;
                if (notch1 | notch2)
                    pos2 <= pos2_inc; // double step
                if (notch2)
                    pos3 <= pos3_inc;
            end

            if (state == IDLE)
                mid <= plug_in;
            else if (state == ROT)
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
    wire _unused = &{1'b0, ui_in[6:5], uio_in[7:5], 1'b0};

endmodule