`timescale 1ns / 1ps

module tb_tt_um_ninzaninja1_ied_coursework;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg  [7:0] ui_in;
    reg  [7:0] uio_in;
    reg        clk;
    reg        rst_n;
    reg        ena;
    wire [7:0] uo_out;
    wire [7:0] uio_oe;
    wire [7:0] uio_out;

    // Unpack DUT outputs
    wire       out_valid    = uo_out[7];
    wire       out_zero     = uo_out[6];
    wire       config_error = uo_out[5];
    wire [4:0] out_result   = uo_out[4:0];

    // Instantiate DUT
    tt_um_ninzaninja1_ied_coursework dut (
        .ui_in  (ui_in),
        .uio_in (uio_in),
        .clk    (clk),
        .rst_n  (rst_n),
        .ena    (ena),
        .uo_out (uo_out),
        .uio_oe (uio_oe),
        .uio_out(uio_out)
    );

    // 100 MHz clock (10 ns period)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // Bookkeeping
    // -------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    task check_eq;
        input [511:0] label;
        input [31:0]  actual;
        input [31:0]  expected;
        begin
            if (actual === expected) begin
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %0s | expected = %0d (0x%0h), got = %0d (0x%0h) @ %0t",
                         label, expected, expected, actual, actual, $time);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Behavioral Enigma M3 Golden Model (independent verification)
    // -------------------------------------------------------------------------
    reg [4:0] gm_pos1, gm_pos2, gm_pos3;
    reg [2:0] gm_s1, gm_s2, gm_s3;
    reg [4:0] gm_p1a, gm_p1b, gm_p2a, gm_p2b;

    function [4:0] gm_mod26_add;
        input [4:0] a, b;
        integer s;
        begin
            s = a + b;
            gm_mod26_add = (s >= 26) ? (s - 26) : s[4:0];
        end
    endfunction

    function [4:0] gm_mod26_sub;
        input [4:0] a, b;
        integer d;
        begin
            d = a + 26 - b;
            gm_mod26_sub = (d >= 26) ? (d - 26) : d[4:0];
        end
    endfunction

    function [4:0] gm_rotor_fwd;
        input [2:0] sel;
        input [4:0] x;
        reg [8*26-1:0] wiring;
        reg [7:0] ch;
        begin
            case (sel)
                3'd0: wiring = "EKMFLGDQVZNTOWYHXUSPAIBRCJ"; // I
                3'd1: wiring = "AJDKSIRUXBLHWTMCQGZNPYFVOE"; // II
                3'd2: wiring = "BDFHJLCPRTXVZNYEIWGAKMUSQO"; // III
                3'd3: wiring = "ESOVPZJAYQUIRHXLNFTGKDCMWB"; // IV
                3'd4: wiring = "VZBRGITYUPSDNHLXAWMJQOFECK"; // V
                default: wiring = "EKMFLGDQVZNTOWYHXUSPAIBRCJ";
            endcase
            ch = wiring[(25 - x)*8 +: 8];
            gm_rotor_fwd = ch - "A";
        end
    endfunction

    function [4:0] gm_rotor_inv;
        input [2:0] sel;
        input [4:0] y;
        integer k;
        begin
            gm_rotor_inv = 5'd0;
            for (k = 0; k < 26; k = k + 1) begin
                if (gm_rotor_fwd(sel, k[4:0]) == y)
                    gm_rotor_inv = k[4:0];
            end
        end
    endfunction

    function [4:0] gm_reflector_b;
        input [4:0] x;
        reg [8*26-1:0] wiring;
        reg [7:0] ch;
        begin
            wiring = "YRUHQSLDPXNGOKMIEBFZCWVJAT";
            ch = wiring[(25 - x)*8 +: 8];
            gm_reflector_b = ch - "A";
        end
    endfunction

    function [4:0] gm_notch;
        input [2:0] sel;
        begin
            case (sel)
                3'd0: gm_notch = 5'd16; // I: Q
                3'd1: gm_notch = 5'd4;  // II: E
                3'd2: gm_notch = 5'd21; // III: V
                3'd3: gm_notch = 5'd9;  // IV: J
                3'd4: gm_notch = 5'd25; // V: Z
                default: gm_notch = 5'd16;
            endcase
        end
    endfunction

    function [4:0] gm_plugboard;
        input [4:0] x;
        reg c1_ok, c2_ok, conflict;
        begin
            c1_ok = (gm_p1a < 26) && (gm_p1b < 26) && (gm_p1a != gm_p1b);
            c2_ok = (gm_p2a < 26) && (gm_p2b < 26) && (gm_p2a != gm_p2b);
            conflict = c1_ok && c2_ok &&
                       ((gm_p2a == gm_p1a) || (gm_p2a == gm_p1b) ||
                        (gm_p2b == gm_p1a) || (gm_p2b == gm_p1b));
            if (c1_ok && x == gm_p1a)
                gm_plugboard = gm_p1b;
            else if (c1_ok && x == gm_p1b)
                gm_plugboard = gm_p1a;
            else if (c2_ok && !conflict && x == gm_p2a)
                gm_plugboard = gm_p2b;
            else if (c2_ok && !conflict && x == gm_p2b)
                gm_plugboard = gm_p2a;
            else
                gm_plugboard = x;
        end
    endfunction

    task gm_init;
        input [2:0] s3, s2, s1;
        input [4:0] p3, p2, p1;
        input [4:0] pa1, pb1, pa2, pb2;
        begin
            gm_s3  = (s3 < 5)  ? s3 : 3'd0;
            gm_s2  = (s2 < 5)  ? s2 : 3'd0;
            gm_s1  = (s1 < 5)  ? s1 : 3'd0;
            gm_pos3 = (p3 < 26) ? p3 : 5'd0;
            gm_pos2 = (p2 < 26) ? p2 : 5'd0;
            gm_pos1 = (p1 < 26) ? p1 : 5'd0;
            gm_p1a = pa1; gm_p1b = pb1;
            gm_p2a = pa2; gm_p2b = pb2;
        end
    endtask

    task gm_encipher;
        input  [4:0] plain;
        output [4:0] cipher;
        reg n1, n2;
        reg [4:0] t;
        begin
            if (plain >= 5'd26) begin
                cipher = plain;
            end else begin
                // Pre-step with double-notch anomaly
                n1 = (gm_pos1 == gm_notch(gm_s1));
                n2 = (gm_pos2 == gm_notch(gm_s2));
                gm_pos1 = (gm_pos1 == 5'd25) ? 5'd0 : (gm_pos1 + 5'd1);
                if (n1 || n2)
                    gm_pos2 = (gm_pos2 == 5'd25) ? 5'd0 : (gm_pos2 + 5'd1);
                if (n2)
                    gm_pos3 = (gm_pos3 == 5'd25) ? 5'd0 : (gm_pos3 + 5'd1);

                // Signal path: Plug -> R1 -> R2 -> R3 -> Refl -> R3^-1 -> R2^-1 -> R1^-1 -> Plug
                t = gm_plugboard(plain);
                t = gm_mod26_sub(gm_rotor_fwd(gm_s1, gm_mod26_add(t, gm_pos1)), gm_pos1);
                t = gm_mod26_sub(gm_rotor_fwd(gm_s2, gm_mod26_add(t, gm_pos2)), gm_pos2);
                t = gm_mod26_sub(gm_rotor_fwd(gm_s3, gm_mod26_add(t, gm_pos3)), gm_pos3);
                t = gm_reflector_b(t);
                t = gm_mod26_sub(gm_rotor_inv(gm_s3, gm_mod26_add(t, gm_pos3)), gm_pos3);
                t = gm_mod26_sub(gm_rotor_inv(gm_s2, gm_mod26_add(t, gm_pos2)), gm_pos2);
                t = gm_mod26_sub(gm_rotor_inv(gm_s1, gm_mod26_add(t, gm_pos1)), gm_pos1);
                cipher = gm_plugboard(t);
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Helper BFM Tasks for Driving DUT
    // -------------------------------------------------------------------------
    // Reset DUT and stream 7 configuration bytes
    task reset_and_configure;
        input [2:0] s3, s2, s1; // s3=Left, s2=Middle, s1=Right (fast)
        input [4:0] p3, p2, p1;
        input [4:0] pa1, pb1, pa2, pb2;
        reg [7:0] cfg_bytes [0:6];
        integer b;
        begin
            // Pack bytes per specification
            cfg_bytes[0] = {s3[1:0], s2[2:0], s1[2:0]};
            cfg_bytes[1] = {p2[1:0], p1[4:0], s3[2]};
            cfg_bytes[2] = {p3[4:0], p2[4:2]};
            cfg_bytes[3] = {3'b000, pa1};
            cfg_bytes[4] = {3'b000, pb1};
            cfg_bytes[5] = {3'b000, pa2};
            cfg_bytes[6] = {3'b000, pb2};

            // Initialize golden model simultaneously
            gm_init(s3, s2, s1, p3, p2, p1, pa1, pb1, pa2, pb2);

            // Assert reset cleanly on negedge
            @(negedge clk);
            rst_n  = 1'b0;
            ena    = 1'b1;
            ui_in  = 8'd0;
            uio_in = 8'd0;
            repeat (2) @(posedge clk);

            // Release reset and drive bytes 0..6 one per clock
            for (b = 0; b < 7; b = b + 1) begin
                @(negedge clk);
                rst_n  = 1'b1;
                uio_in = cfg_bytes[b];
                @(posedge clk);
            end

            // Wait 2 cycles for config_loaded (cycle 7) and pos1..3 load (cycle 8)
            @(negedge clk);
            uio_in = 8'd0;
            repeat (2) @(posedge clk);
            #1;
        end
    endtask

    // Strobe a single 5-bit code into DUT and wait for out_valid
    task send_char;
        input  [4:0] char_in;
        output [4:0] char_out;
        integer timeout;
        begin
            // Rising edge of ui_in[7]
            @(negedge clk);
            ui_in = {1'b1, 2'b00, char_in};
            @(posedge clk); // stb1 captures 1, in captures char_in

            // Return strobe low
            @(negedge clk);
            ui_in = {1'b0, 2'b00, char_in};
            @(posedge clk); // go triggers on this clock edge
            #1;

            // Poll until out_valid asserts (1 cycle for invalid >=26, 8 cycles for valid)
            timeout = 0;
            while (out_valid !== 1'b1 && timeout < 25) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (timeout >= 25) begin
                $display("[FAIL] Timeout waiting for out_valid on input %0d @ %0t", char_in, $time);
                fail_count = fail_count + 1;
            end

            char_out = out_result;
            check_eq("uo_out[6] always 0", out_zero, 1'b0);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main Test Suite
    // -------------------------------------------------------------------------
    reg [4:0] dut_c, gm_c;
    reg [4:0] cipher_buf [0:15];
    reg [4:0] plain_buf  [0:15];
    integer i;

    initial begin
        $dumpfile("enigma_tb.vcd");
        $dumpvars(0, tb_tt_um_ninzaninja1_ied_coursework);

        ui_in  = 8'd0;
        uio_in = 8'd0;
        rst_n  = 1'b0;
        ena    = 1'b1;

        // =====================================================================
        // TEST 1: Standard Historical Enigma M3 Test (AAAAA -> BDZGO / AAAA -> BDZG)
        // Rotors (L-M-R): I - II - III (0, 1, 2), Start: A A A (0, 0, 0), No Plugs
        // =====================================================================
        $display("--- TEST 1: Standard AAAA / AAAAA Historical Vector & Reciprocity ---");
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd31, 5'd31, 5'd31, 5'd31);
        check_eq("T1 config_loaded", dut.config_loaded, 1'b1);
        check_eq("T1 config_error",  config_error,      1'b0);

        // Encrypt A A A A A -> expected B D Z G O (1, 3, 25, 6, 14)
        for (i = 0; i < 5; i = i + 1) begin
            send_char(5'd0, dut_c);
            gm_encipher(5'd0, gm_c);
            cipher_buf[i] = dut_c;
            check_eq("T1 AAAAA vs Golden Model", dut_c, gm_c);
        end
        check_eq("T1 char 0 == B (1)",  cipher_buf[0], 5'd1);
        check_eq("T1 char 1 == D (3)",  cipher_buf[1], 5'd3);
        check_eq("T1 char 2 == Z (25)", cipher_buf[2], 5'd25);
        check_eq("T1 char 3 == G (6)",  cipher_buf[3], 5'd6);
        check_eq("T1 char 4 == O (14)", cipher_buf[4], 5'd14);

        // Reciprocity check: reset to AAA and feed BDZGO -> must return AAAAA
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd31, 5'd31, 5'd31, 5'd31);
        for (i = 0; i < 5; i = i + 1) begin
            send_char(cipher_buf[i], dut_c);
            check_eq("T1 Reciprocity decrypt -> A (0)", dut_c, 5'd0);
        end

        // =====================================================================
        // TEST 2: Double-Stepping (Double Notch) & Z->A Wrap-Around
        // Rotors: I - II - III (Notches: Q=16, E=4, V=21)
        // Start: A D U (0, 3, 20) -> ADV -> AEW -> BFX (double step!) -> BFY
        // =====================================================================
        $display("--- TEST 2: Double-Stepping Anomaly & Wrap-Around ---");
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd3, 5'd20, 5'd31, 5'd31, 5'd31, 5'd31);

        // Step 1: ADU -> ADV (0, 3, 21)
        send_char(5'd0, dut_c); gm_encipher(5'd0, gm_c);
        check_eq("T2 step 1 cipher", dut_c, gm_c);
        check_eq("T2 step 1 pos3", dut.pos3, 5'd0);
        check_eq("T2 step 1 pos2", dut.pos2, 5'd3);
        check_eq("T2 step 1 pos1", dut.pos1, 5'd21);

        // Step 2: ADV -> AEW (0, 4, 22) [right notch V triggers middle step to E]
        send_char(5'd0, dut_c); gm_encipher(5'd0, gm_c);
        check_eq("T2 step 2 cipher", dut_c, gm_c);
        check_eq("T2 step 2 pos3", dut.pos3, 5'd0);
        check_eq("T2 step 2 pos2", dut.pos2, 5'd4);
        check_eq("T2 step 2 pos1", dut.pos1, 5'd22);

        // Step 3: AEW -> BFX (1, 5, 23) [middle notch E double-steps middle & steps left!]
        send_char(5'd0, dut_c); gm_encipher(5'd0, gm_c);
        check_eq("T2 step 3 double-step cipher", dut_c, gm_c);
        check_eq("T2 step 3 double-step pos3 (B=1)", dut.pos3, 5'd1);
        check_eq("T2 step 3 double-step pos2 (F=5)", dut.pos2, 5'd5);
        check_eq("T2 step 3 double-step pos1 (X=23)", dut.pos1, 5'd23);

        // Step 4: BFX -> BFY (1, 5, 24) [normal single step]
        send_char(5'd0, dut_c); gm_encipher(5'd0, gm_c);
        check_eq("T2 step 4 cipher", dut_c, gm_c);
        check_eq("T2 step 4 pos3", dut.pos3, 5'd1);
        check_eq("T2 step 4 pos2", dut.pos2, 5'd5);
        check_eq("T2 step 4 pos1", dut.pos1, 5'd24);

        // Triple Z->A wrap-around: Rotors V-V-V (notch Z=25), Start ZZZ (25, 25, 25) -> AAA (0, 0, 0)
        reset_and_configure(3'd4, 3'd4, 3'd4, 5'd25, 5'd25, 5'd25, 5'd31, 5'd31, 5'd31, 5'd31);
        send_char(5'd12, dut_c); gm_encipher(5'd12, gm_c);
        check_eq("T2 ZZZ->AAA cipher", dut_c, gm_c);
        check_eq("T2 ZZZ->AAA pos3", dut.pos3, 5'd0);
        check_eq("T2 ZZZ->AAA pos2", dut.pos2, 5'd0);
        check_eq("T2 ZZZ->AAA pos1", dut.pos1, 5'd0);

        // =====================================================================
        // TEST 3: All 5 Rotors (IV-V-II) + 2 Valid Plugboard Pairs + Reciprocity
        // Plugs: A<->M (0, 12) and E<->Z (4, 25), Start: X Y Z (23, 24, 25)
        // =====================================================================
        $display("--- TEST 3: Rotors IV-V-II + 2 Plugboard Pairs + Reciprocity ---");
        reset_and_configure(3'd3, 3'd4, 3'd1, 5'd23, 5'd24, 5'd25, 5'd0, 5'd12, 5'd4, 5'd25);
        check_eq("T3 config_error == 0", config_error, 1'b0);

        // Encrypt 10-letter message covering plugged & unplugged letters
        plain_buf[0] = 5'd0;  plain_buf[1] = 5'd4;  plain_buf[2] = 5'd12; plain_buf[3] = 5'd25;
        plain_buf[4] = 5'd7;  plain_buf[5] = 5'd14; plain_buf[6] = 5'd20; plain_buf[7] = 5'd18;
        plain_buf[8] = 5'd4;  plain_buf[9] = 5'd0;

        for (i = 0; i < 10; i = i + 1) begin
            send_char(plain_buf[i], dut_c);
            gm_encipher(plain_buf[i], gm_c);
            cipher_buf[i] = dut_c;
            check_eq("T3 Plugboard + IV-V-II encrypt", dut_c, gm_c);
        end

        // Decrypt back to plaintext
        reset_and_configure(3'd3, 3'd4, 3'd1, 5'd23, 5'd24, 5'd25, 5'd0, 5'd12, 5'd4, 5'd25);
        for (i = 0; i < 10; i = i + 1) begin
            send_char(cipher_buf[i], dut_c);
            check_eq("T3 Plugboard + IV-V-II decrypt", dut_c, plain_buf[i]);
        end

        // =====================================================================
        // TEST 4: Plugboard Edge Cases (Half-Unused, Self-Loop, Conflicting Pair)
        // =====================================================================
        $display("--- TEST 4: Plugboard Edge Cases ---");
        // 4a: Half-unused cable 1 {31, 3} (must NOT clamp 31 to A=0!), valid cable 2 {10, 20}
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd31, 5'd3, 5'd10, 5'd20);
        for (i = 0; i < 6; i = i + 1) begin
            send_char(i[4:0], dut_c);
            gm_encipher(i[4:0], gm_c);
            check_eq("T4a Half-unused cable 1 ignored", dut_c, gm_c);
        end

        // 4b: Self-loop cable 1 {5, 5}, conflicting cable 2 {1, 2} after valid cable 1 {0, 1}
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd0, 5'd1, 5'd1, 5'd2);
        for (i = 0; i < 6; i = i + 1) begin
            send_char(i[4:0], dut_c);
            gm_encipher(i[4:0], gm_c);
            check_eq("T4b Conflicting cable 2 rejected", dut_c, gm_c);
        end

        // =====================================================================
        // TEST 5: Boundary Rotor Numbers (5, 6, 7) & Out-of-Range Positions (26..31)
        // =====================================================================
        $display("--- TEST 5: Boundary Rotor Numbers & Positions ---");
        // Invalid rotors 5, 6, 7 -> must raise config_error and fall back to Rotor I (0)
        // Invalid positions 26, 29, 31 -> must clamp to 0 (A)
        reset_and_configure(3'd7, 3'd6, 3'd5, 5'd31, 5'd29, 5'd26, 5'd31, 5'd31, 5'd31, 5'd31);
        check_eq("T5 config_error asserted for rotors 5..7", config_error, 1'b1);
        check_eq("T5 slot3 fallback to I (0)", dut.slot3_sel, 3'd0);
        check_eq("T5 slot2 fallback to I (0)", dut.slot2_sel, 3'd0);
        check_eq("T5 slot1 fallback to I (0)", dut.slot1_sel, 3'd0);
        check_eq("T5 pos3 clamped to 0", dut.pos3, 5'd0);
        check_eq("T5 pos2 clamped to 0", dut.pos2, 5'd0);
        check_eq("T5 pos1 clamped to 0", dut.pos1, 5'd0);

        for (i = 0; i < 4; i = i + 1) begin
            send_char(5'd0, dut_c);
            gm_encipher(5'd0, gm_c); // gm_init automatically mapped invalid slots->0 and pos->0
            check_eq("T5 fallback Rotor I-I-I @ AAA encryption", dut_c, gm_c);
        end

        // =====================================================================
        // TEST 6: Invalid Letter Inputs (>= 26), Boundary Letters (0, 25), Busy Strobe & ena
        // =====================================================================
        $display("--- TEST 6: Invalid Inputs, Boundary Letters, Busy Strobe & ena ---");
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd2, 5'd3, 5'd4, 5'd31, 5'd31, 5'd31, 5'd31);

        // Send invalid letter 26 (first out-of-range value) -> passthrough, NO rotor step!
        send_char(5'd26, dut_c);
        check_eq("T6 invalid 26 passthrough", dut_c, 5'd26);
        check_eq("T6 invalid 26 pos3 unchanged", dut.pos3, 5'd2);
        check_eq("T6 invalid 26 pos2 unchanged", dut.pos2, 5'd3);
        check_eq("T6 invalid 26 pos1 unchanged", dut.pos1, 5'd4);

        // Send invalid letter 31 (max 5-bit value) -> passthrough, NO rotor step!
        send_char(5'd31, dut_c);
        check_eq("T6 invalid 31 passthrough", dut_c, 5'd31);
        check_eq("T6 invalid 31 pos1 unchanged", dut.pos1, 5'd4);

        // Boundary valid letters: 0 (A) and 25 (Z)
        send_char(5'd0, dut_c);  gm_encipher(5'd0, gm_c);
        check_eq("T6 boundary letter 0 (A)", dut_c, gm_c);
        send_char(5'd25, dut_c); gm_encipher(5'd25, gm_c);
        check_eq("T6 boundary letter 25 (Z)", dut_c, gm_c);

        // Busy strobe rejection: start encrypting 'A' (0), then pulse strobe mid-ROT
        @(negedge clk); ui_in = {1'b1, 2'b00, 5'd0};
        @(posedge clk);
        @(negedge clk); ui_in = {1'b0, 2'b00, 5'd0};
        @(posedge clk); // Now in ROT (cnt=0)
        // Attempt spurious strobe with letter 'Z' (25) while busy in ROT
        @(negedge clk); ui_in = {1'b1, 2'b00, 5'd25};
        @(posedge clk);
        @(negedge clk); ui_in = {1'b0, 2'b00, 5'd25};
        // Wait for original encryption of 'A' (0) to finish
        while (out_valid !== 1'b1) @(posedge clk);
        #1;
        gm_encipher(5'd0, gm_c);
        check_eq("T6 spurious strobe during ROT ignored", out_result, gm_c);

        // ena == 0 gating: strobe while ena=0 must not trigger encryption or rotor step
        @(negedge clk);
        ena   = 1'b0;
        ui_in = {1'b1, 2'b00, 5'd5};
        @(posedge clk);
        @(negedge clk);
        ui_in = {1'b0, 2'b00, 5'd5};
        repeat (4) @(posedge clk);
        #1;
        check_eq("T6 ena=0 keeps state IDLE", dut.state, 2'd0);
        check_eq("T6 ena=0 does not step pos1", dut.pos1, gm_pos1);
        ena = 1'b1;

        // =====================================================================
        // TEST 7: Resetting Behavior at Different Pipeline Times
        // =====================================================================
        $display("--- TEST 7: Reset Mid-Config, Mid-Encryption & Between Characters ---");

        // 7a: Reset mid-configuration (after streaming only 3 of 7 bytes, with invalid rotor=7)
        @(negedge clk); rst_n = 1'b0; uio_in = 8'd0;
        repeat (2) @(posedge clk);
        @(negedge clk); rst_n = 1'b1; uio_in = 8'hFF; // byte 0 with invalid rotors -> sets config_error
        @(posedge clk);
        @(negedge clk); uio_in = 8'hFF; // byte 1
        @(posedge clk);
        @(negedge clk); uio_in = 8'hFF; // byte 2
        @(posedge clk);
        // Assert reset abruptly mid-config!
        @(negedge clk); rst_n = 1'b0; uio_in = 8'd0;
        repeat (2) @(posedge clk);
        #1;
        check_eq("T7a mid-config reset clears config_loaded", dut.config_loaded, 1'b0);
        check_eq("T7a mid-config reset clears config_error",  config_error,      1'b0);
        check_eq("T7a mid-config reset resets plug1_a to 31", dut.plug1_a,       5'd31);

        // Now load a clean valid configuration and verify normal operation
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd31, 5'd31, 5'd31, 5'd31);
        send_char(5'd0, dut_c);
        check_eq("T7a post-abort clean config produces B (1)", dut_c, 5'd1);

        // 7b: Reset mid-encryption (inside ROT state at cnt == 3, reflector stage)
        @(negedge clk); ui_in = {1'b1, 2'b00, 5'd0};
        @(posedge clk);
        @(negedge clk); ui_in = {1'b0, 2'b00, 5'd0};
        repeat (4) @(posedge clk); // Advance to cnt == 3 inside ROT
        #1;
        check_eq("T7b verify DUT is inside ROT state", dut.state, 2'd1);

        // Assert reset mid-ROT!
        @(negedge clk); rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1;
        check_eq("T7b mid-ROT reset returns state to IDLE", dut.state, 2'd0);
        check_eq("T7b mid-ROT reset clears out_valid",     out_valid, 1'b0);
        check_eq("T7b mid-ROT reset clears pos1",          dut.pos1,  5'd0);

        // Reconfigure and verify clean operation after mid-ROT reset
        reset_and_configure(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0, 5'd31, 5'd31, 5'd31, 5'd31);
        send_char(5'd0, dut_c);
        check_eq("T7b post-mid-ROT reset encrypts A -> B (1)", dut_c, 5'd1);

        // 7c: Reset between characters after valid result is sitting on output
        @(negedge clk); rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1;
        check_eq("T7c inter-char reset clears out_valid", out_valid, 1'b0);
        check_eq("T7c inter-char reset clears result",    out_result, 5'd0);

        // =====================================================================
        // Summary
        // =====================================================================
        $display("=========================================================");
        $display("TESTBENCH COMPLETE: %0d PASSED, %0d FAILED", pass_count, fail_count);
        $display("=========================================================");
        if (fail_count != 0)
            $fatal(1, "Enigma verification failed!");
        $finish;
    end

endmodule