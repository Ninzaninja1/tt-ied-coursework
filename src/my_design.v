// =============================================================================
//  Configuration stream (one byte per clock after reset is released):
//    byte 0 = {slot3_sel[1:0], slot2_sel[2:0], slot1_sel[2:0]}
//    byte 1 = {pos2[1:0], pos1[4:0], slot3_sel[2]}
//    byte 2 = {pos3[4:0], pos2[4:2]}
//    byte 3  = plug cable 1,  letter A   (uio_in[4:0], upper 3 bits ignored)
//    byte 4  = plug cable 1,  letter B
//    byte 5  = plug cable 2,  letter A
//    byte 6  = plug cable 2,  letter B
//      ...
//    byte 21 = plug cable 10, letter A
//    byte 22 = plug cable 10, letter B
//
//  slot1 = right (fast) rotor
//
//  Plugboard: up to 10 cables, each swaps two letters (A<->B and B<->A). All 20 plug bytes must always be sent. To leave a cable unused, send a letter code >= 26 (e.g. 31) for either end of it.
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
        in <= ui_in[4:0];

        if (!rst_n) begin
            stb1 <= 1'b0;
            stb2 <= 1'b0;
        end else begin
            stb1 <= ui_in[7];
            stb2 <= stb1;
        end
    end

    wire trig = stb1 & ~stb2; // rising edge of strobe
    wire letter_ok = (in < 5'd26);

    // ------------------------------------------------------------------
    // Config state
    // ------------------------------------------------------------------
    
    // All 10 cables in one register, 5 bits per letter so i = 0 is cable 1
    // cable i letter A = plug_reg[10*i]
    // cable i letter B = plug_reg[10*i + 5]      
    reg [99:0] plug_reg;

    reg [4:0] config_counter; // 0..22
    reg       config_loaded;

    // 000 = I ; 001 = II ; 010 = III ; 011 = IV ; 100 = V Rotor selection
    // VI, VII and VIII are invalid and are mapped to rotor I at load time.
    reg [2:0] slot1_sel, slot2_sel, slot3_sel;

    reg [4:0] pos1, pos2, pos3; // rotor offsets

    // set if any rotor select (>= 5) was invalid during config; shown on uo_out[5]
    reg config_error;

    always @(posedge clk) begin
        if (!rst_n) begin
            config_counter <= 5'd0;
            config_loaded  <= 1'b0;
        end else if (!config_loaded) begin
            // last byte (counter 22) indicates config is loaded
            if (config_counter == 5'd22)
                config_loaded <= 1'b1;
            else
                config_counter <= config_counter + 5'd1;
        end
    end

    reg [1:0] state; // either IDLE or ROT

    localparam [1:0] IDLE = 2'd0, ROT  = 2'd1;

    // ------------------------------------------------------------------
    // LUTS
    // ------------------------------------------------------------------
    `include "rotor_luts.vh"

    // ------------------------------------------------------------------
    // Rotor stepping
    // ------------------------------------------------------------------
    wire notch1 = (pos1 == notch_of(slot1_sel));
    wire notch2 = (pos2 == notch_of(slot2_sel));

    wire [4:0] pos1_inc = (pos1 == 5'd25) ? 5'd0 : pos1 + 5'd1;
    wire [4:0] pos2_inc = (pos2 == 5'd25) ? 5'd0 : pos2 + 5'd1;
    wire [4:0] pos3_inc = (pos3 == 5'd25) ? 5'd0 : pos3 + 5'd1;

    wire go = trig & ena & config_loaded & (state == IDLE);

    // ------------------------------------------------------------------
    // Config load (rotor selects, positions, plugboard) + rotor stepping.
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst_n && !config_loaded) begin
            case (config_counter)
                5'd0: begin
                    slot1_sel <= (uio_in[2:0] < 3'd5) ? uio_in[2:0] : 3'd0; 
                    slot2_sel <= (uio_in[5:3] < 3'd5) ? uio_in[5:3] : 3'd0;
                    slot3_sel <= {1'b0, uio_in[7:6]};   // top bit comes in byte 1
                end

                5'd1: begin
                    pos1      <= (uio_in[5:1] < 5'd26) ? uio_in[5:1] : 5'd0;
                    pos2      <= {3'd0, uio_in[7:6]};   // pos2[1:0], upper bits in byte 2
                    slot3_sel <= ({uio_in[0], slot3_sel[1:0]} < 3'd5) ? {uio_in[0], slot3_sel[1:0]} : 3'd0;
                end

                5'd2: begin
                    pos3 <= (uio_in[7:3] < 5'd26) ? uio_in[7:3] : 5'd0;
                    pos2 <= ({uio_in[2:0], pos2[1:0]} < 5'd26) ? {uio_in[2:0], pos2[1:0]} : 5'd0;
                end

                default: begin
                    // bytes 3 to 22 are the 20 plug letters
                    // odd bytes = letter A & even = letter B.
                    if (!config_counter[0]) begin
                        // letter A is at plug_reg[99:95].
                        // If either end is >= 26, set B = A so invalid
                        if (uio_in[4:0] >= 5'd26 || plug_reg[99:95] >= 5'd26)
                            plug_reg <= {plug_reg[99:95], plug_reg[99:95], plug_reg[94:5]};
                        else
                            plug_reg <= {uio_in[4:0], plug_reg[99:95], plug_reg[94:5]};
                    end else begin
                        plug_reg <= {uio_in[4:0], plug_reg[99:5]};
                    end
                end
            endcase

        end else if (rst_n && go && letter_ok) begin
            // Step first, then process the current character.
            pos1 <= pos1_inc;
            if (notch1 | notch2)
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
                    // CLAUDE: slot1 / slot2 are complete in byte 0
                    if (uio_in[2:0] >= 3'd5 || uio_in[5:3] >= 3'd5)
                        config_error <= 1'b1;
                end
                5'd1: begin
                    // CLAUDE: slot3 is only complete now (bit 2 arrives in byte 1)
                    if ({uio_in[0], slot3_sel[1:0]} >= 3'd5)
                        config_error <= 1'b1;
                end
                default: ;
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

            if (s >= 6'd26)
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

            if (d >= 6'd26)
                mod26_sub = d[4:0] - 5'd26;
            else
                mod26_sub = d[4:0];
        end
    endfunction

    // ------------------------------------------------------------------
    // Plugboard: x XOR OR_i( match_i ? (a_i XOR b_i) : 0 )
    //   x == a  ->  x XOR a XOR b = b
    //   x == b  ->  x XOR a XOR b = a
    //   a == b  ->  delta = 0 (cable is a no-op; used for unused cables)
    // ------------------------------------------------------------------
    function [4:0] plugboard; 
        input [4:0]  x; // input letter
        input [99:0] plugs; // same layout as plug_reg
        integer i;
        reg [4:0] a, b, d;
        begin
            d = 5'd0;
            for (i = 0; i < 10; i = i + 1) begin
                a = plugs[10*i +: 5];
                b = plugs[10*i + 5 +: 5];
                if (x == a || x == b)
                    d = d | (a ^ b);
            end
            plugboard = x ^ d;
        end
    endfunction

    // ------------------------------------------------------------------
    // Stages of machine
    // ------------------------------------------------------------------
    reg [4:0] mid; // intermediate value that keeps getting replaced
    reg [2:0] cnt; // counter for which stage
    // CLAUDE: 'state' reg and IDLE/ROT localparams moved up above the config block
    reg [4:0] result;
    reg valid;

    reg [1:0] curr_segment; // 2'd0 forward, 2'd1 reflector, 2'd2 inverse
    reg [2:0] curr_rotor_slot; // which rotor slot to use
    reg [4:0] curr_pos; // letter offset for each rotor

    always @(*) begin
        curr_segment = 2'd0;
        curr_rotor_slot  = slot1_sel;
        curr_pos  = pos1;

        case (cnt) // select stage and params for that stage
            3'd0: begin
                curr_segment = 2'd0;
                curr_rotor_slot  = slot1_sel;
                curr_pos  = pos1;
            end

            3'd1: begin
                curr_segment = 2'd0;
                curr_rotor_slot  = slot2_sel;
                curr_pos  = pos2;
            end

            3'd2: begin
                curr_segment = 2'd0;
                curr_rotor_slot  = slot3_sel;
                curr_pos  = pos3;
            end

            3'd3: begin
                curr_segment = 2'd1;
                curr_rotor_slot  = 3'b000;
                curr_pos  = 5'd0;
            end

            3'd4: begin
                curr_segment = 2'd2;
                curr_rotor_slot  = slot3_sel;
                curr_pos  = pos3;
            end

            3'd5: begin
                curr_segment = 2'd2;
                curr_rotor_slot  = slot2_sel;
                curr_pos  = pos2;
            end

            3'd6: begin
                curr_segment = 2'd2;
                curr_rotor_slot  = slot1_sel;
                curr_pos  = pos1;
            end

            // cnt 7 is the plugboard output stage: the rotor datapath is not used
            default: begin
                curr_segment = 2'd0;
                curr_rotor_slot  = slot1_sel;
                curr_pos  = pos1;
            end
        endcase
    end

    // ------------------------------------------------------------------
    // Rotor datapath (one stage per clock)
    // ------------------------------------------------------------------
    wire [4:0] shifted  = mod26_add(mid, curr_pos);
    wire [4:0] fwd_out  = apply_rotor(curr_rotor_slot, shifted);
    wire [4:0] inv_out  = apply_rotor_inv(curr_rotor_slot, shifted);
    wire [4:0] refl_out = apply_reflector(mid);

    reg [4:0] stage_out;

    always @(*) begin
        case (curr_segment) // 2'd1 = reflector, 2'd2 = inverse rotor, 2'd0 = forward rotor.
            2'd0: stage_out = mod26_sub(fwd_out, curr_pos);
            2'd1: stage_out = refl_out;
            2'd2: stage_out = mod26_sub(inv_out, curr_pos);
            default: stage_out = mid;
        endcase
    end

    // ------------------------------------------------------------------
    // Plugboard
    // IDLE        in -> plugboard -> mid
    // ROT(final)  mid -> plugboard -> result
    // ------------------------------------------------------------------
    wire [4:0] plug_x = (state == IDLE) ? in : mid;
    wire [4:0] plug_y = plugboard(plug_x, plug_reg);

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
                    if (cnt == 3'd7) begin // cnt 0 to 6: rotor stages & cnt 7: plugboard out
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

    always @(posedge clk) begin // keyboard letter through the plugboard
        if (state == IDLE)
            mid <= plug_y;
        else if (state == ROT)
            mid <= stage_out;
    end

    // ------------------------------------------------------------------
    // Outputs
    // ------------------------------------------------------------------
    assign uo_out  = {valid, 1'b0, config_error, result}; 
    assign uio_oe  = 8'd0;
    assign uio_out = 8'd0;

    // Unused inputs
    wire _unused = &{1'b0, ui_in[6:5], 1'b0};

endmodule