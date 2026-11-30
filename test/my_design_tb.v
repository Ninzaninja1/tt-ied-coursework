`timescale 1ns/1ps

module tb;

    // Top-level signals
    logic       clk;
    logic       rst_n;
    logic       ena;
    logic [7:0] ui_in;
    logic [7:0] uio_in;
    wire  [7:0] uo_out;
    wire  [7:0] uio_oe;
    wire  [7:0] uio_out;

    // Convenience aliases for outputs
    wire       out_valid        = uo_out[7];
    wire       out_config_error = uo_out[5];
    wire [4:0] out_result       = uo_out[4:0];

    // Shared plugboard config & lookup tables (avoids unpacked task ports in iverilog)
    logic [4:0] cfg_plug_a [0:9];
    logic [4:0] cfg_plug_b [0:9];
    logic [4:0] active_plug_map [0:25];

    // Instantiate DUT
    tt_um_ninzaninja1_ied_coursework dut (
        .ui_in   (ui_in),
        .uio_in  (uio_in),
        .clk     (clk),
        .rst_n   (rst_n),
        .ena     (ena),
        .uo_out  (uo_out),
        .uio_oe  (uio_oe),
        .uio_out (uio_out)
    );

    // 100 MHz clock (10 ns period)
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Test tracking
    int pass_count = 0;
    int fail_count = 0;

    task automatic check_cond(input bit cond, input string msg);
        if (cond) begin
            pass_count++;
            $display("[PASS] %0t ns: %s", $time, msg);
        end else begin
            fail_count++;
            $display("[FAIL] %0t ns: %s", $time, msg);
        end
    endtask

    // =========================================================================
    // Golden Enigma model helpers
    // =========================================================================
    function automatic logic [4:0] gold_mod26_add(input logic [4:0] a, input logic [4:0] b);
        int sum_val;
        sum_val = int'(a) + int'(b);
        if (sum_val >= 26)
            sum_val = sum_val - 26;
        return logic'(sum_val[4:0]);
    endfunction

    function automatic logic [4:0] gold_mod26_sub(input logic [4:0] a, input logic [4:0] b);
        int diff_val;
        diff_val = int'(a) + 26 - int'(b);
        if (diff_val >= 26)
            diff_val = diff_val - 26;
        return logic'(diff_val[4:0]);
    endfunction

    function automatic logic [4:0] gold_fwd_rotor(input logic [2:0] sel, input logic [4:0] x);
        case (sel)
            3'd0:    gold_fwd_rotor = dut.I(x);
            3'd1:    gold_fwd_rotor = dut.II(x);
            3'd2:    gold_fwd_rotor = dut.III(x);
            3'd3:    gold_fwd_rotor = dut.IV(x);
            3'd4:    gold_fwd_rotor = dut.V(x);
            default: gold_fwd_rotor = 5'd0;
        endcase
    endfunction

    function automatic logic [4:0] gold_inv_rotor(input logic [2:0] sel, input logic [4:0] x);
        case (sel)
            3'd0:    gold_inv_rotor = dut.I_inv(x);
            3'd1:    gold_inv_rotor = dut.II_inv(x);
            3'd2:    gold_inv_rotor = dut.III_inv(x);
            3'd3:    gold_inv_rotor = dut.IV_inv(x);
            3'd4:    gold_inv_rotor = dut.V_inv(x);
            default: gold_inv_rotor = 5'd0;
        endcase
    endfunction

    function automatic logic [4:0] gold_notch(input logic [2:0] sel);
        case (sel)
            3'd0:    gold_notch = 5'd16; // Q
            3'd1:    gold_notch = 5'd4;  // E
            3'd2:    gold_notch = 5'd21; // V
            3'd3:    gold_notch = 5'd9;  // J
            3'd4:    gold_notch = 5'd25; // Z
            default: gold_notch = 5'd0;
        endcase
    endfunction

    // Encrypt one letter using active_plug_map and return updated rotor positions
    task automatic golden_encrypt(
        input  logic [2:0] s1, s2, s3,
        inout  logic [4:0] p1, p2, p3,
        input  logic [4:0] letter_in,
        output logic [4:0] letter_out
    );
        logic       n1, n2;
        logic [4:0] cur;
        logic [4:0] sh;

        // Invalid letter passes straight through without stepping
        if (letter_in >= 5'd26) begin
            letter_out = letter_in;
            return;
        end

        n1 = (p1 == gold_notch(s1));
        n2 = (p2 == gold_notch(s2));

        // Step first
        p1 = gold_mod26_add(p1, 5'd1);
        if (n1 || n2)
            p2 = gold_mod26_add(p2, 5'd1);
        if (n2)
            p3 = gold_mod26_add(p3, 5'd1);

        // Plugboard in
        cur = active_plug_map[letter_in];

        // Forward: slot1 -> slot2 -> slot3
        sh  = gold_mod26_add(cur, p1);
        cur = gold_mod26_sub(gold_fwd_rotor(s1, sh), p1);

        sh  = gold_mod26_add(cur, p2);
        cur = gold_mod26_sub(gold_fwd_rotor(s2, sh), p2);

        sh  = gold_mod26_add(cur, p3);
        cur = gold_mod26_sub(gold_fwd_rotor(s3, sh), p3);

        // Reflector
        cur = dut.apply_reflector(cur);

        // Inverse: slot3 -> slot2 -> slot1
        sh  = gold_mod26_add(cur, p3);
        cur = gold_mod26_sub(gold_inv_rotor(s3, sh), p3);

        sh  = gold_mod26_add(cur, p2);
        cur = gold_mod26_sub(gold_inv_rotor(s2, sh), p2);

        sh  = gold_mod26_add(cur, p1);
        cur = gold_mod26_sub(gold_inv_rotor(s1, sh), p1);

        // Plugboard out
        letter_out = active_plug_map[cur];
    endtask

    // =========================================================================
    // Helper tasks for reset, plugboard setup, config loading, and sending
    // =========================================================================
    task automatic apply_reset(input int cycles = 3);
        rst_n  = 1'b0;
        ena    = 1'b0;
        ui_in  = 8'h00;
        uio_in = 8'h00;
        repeat (cycles) @(posedge clk);
        rst_n  = 1'b1;
        ena    = 1'b1;
        @(posedge clk);
    endtask

    task automatic set_no_plugs;
        int i;
        for (i = 0; i < 10; i++) begin
            cfg_plug_a[i] = 5'd31;
            cfg_plug_b[i] = 5'd31;
        end
    endtask

    task automatic rebuild_active_plug_map;
        int i;
        logic [4:0] a, b;

        for (i = 0; i < 26; i++) begin
            active_plug_map[i] = logic'(i[4:0]);
        end

        for (i = 0; i < 10; i++) begin
            a = cfg_plug_a[i];
            b = cfg_plug_b[i];
            if (a < 5'd26 && b < 5'd26) begin
                active_plug_map[a] = b;
                active_plug_map[b] = a;
            end
        end
    endtask

    // Sends all 23 configuration bytes (bytes 0..22) from s1/s2/s3, p1/p2/p3, cfg_plug_a/b
    task automatic load_config(
        input logic [2:0] s1,
        input logic [2:0] s2,
        input logic [2:0] s3,
        input logic [4:0] p1,
        input logic [4:0] p2,
        input logic [4:0] p3
    );
        logic [7:0] cfg_bytes [0:22];
        int i;

        rebuild_active_plug_map();

        // Byte 0: {slot3[1:0], slot2[2:0], slot1[2:0]}
        cfg_bytes[0] = {s3[1:0], s2, s1};

        // Byte 1: {pos2[1:0], pos1[4:0], slot3[2]}
        cfg_bytes[1] = {p2[1:0], p1, s3[2]};

        // Byte 2: {pos3[4:0], pos2[4:2]}
        cfg_bytes[2] = {p3, p2[4:2]};

        // Bytes 3..22: 10 plugboard pairs
        for (i = 0; i < 10; i++) begin
            cfg_bytes[3 + 2*i]     = {3'b000, cfg_plug_a[i]};
            cfg_bytes[3 + 2*i + 1] = {3'b000, cfg_plug_b[i]};
        end

        for (i = 0; i < 23; i++) begin
            uio_in = cfg_bytes[i];
            @(posedge clk);
        end

        uio_in = 8'h00;
        @(posedge clk);
    endtask

    // Pulses strobe (ui_in[7]) with letter_in and waits for valid output
    task automatic send_letter(
        input  logic [4:0] letter_in,
        output logic [4:0] letter_out,
        input  bit         print_stages = 1'b0
    );
        int timeout;

        // Ensure strobe starts low
        ui_in = {1'b0, 2'b00, letter_in};
        @(posedge clk);

        // Rising edge of ui_in[7]
        ui_in = {1'b1, 2'b00, letter_in};
        @(posedge clk);

        // Return strobe low
        ui_in = {1'b0, 2'b00, letter_in};

        timeout = 0;
        while (!out_valid && timeout < 30) begin
            if (print_stages) begin
                $display("    [clk %0t] state=%0d cnt=%0d seg=%0d slot=%0d pos=%0d mid=%0d stage_out=%0d",
                         $time, dut.state, dut.cnt, dut.curr_segment,
                         dut.curr_rotor_slot, dut.curr_pos, dut.mid, dut.stage_out);
            end
            @(posedge clk);
            timeout++;
        end

        letter_out = out_result;
        if (timeout >= 30) begin
            $display("[ERROR] %0t ns: Timed out waiting for out_valid", $time);
            fail_count++;
        end
    endtask

    // =========================================================================
    // Main test sequence
    // =========================================================================
    initial begin
        logic [4:0] p1, p2, p3;
        logic [4:0] exp_p1, exp_p2, exp_p3;
        logic [4:0] exp_out, got_out, roundtrip_out;
        logic [2:0] s1, s2, s3;
        int i, k;

        set_no_plugs();
        rebuild_active_plug_map();

        // ---------------------------------------------------------------------
        // Test 1: Reset & power-up defaults (no remnants)
        // ---------------------------------------------------------------------
        $display("\n--- Test 1: Reset & Power-Up Defaults ---");
        apply_reset(3);
        check_cond(dut.config_loaded == 1'b0, "config_loaded is 0 after reset");
        check_cond(out_config_error == 1'b0, "config_error is 0 after reset");
        check_cond(out_valid == 1'b0, "valid is 0 after reset");
        check_cond(dut.pos1 == 5'd0 && dut.pos2 == 5'd0 && dut.pos3 == 5'd0,
                   "Rotor positions are 0 after reset");

        // ---------------------------------------------------------------------
        // Test 2: "AAAAA" with no plugboard across rotor combinations (0,0,0)
        // ---------------------------------------------------------------------
        $display("\n--- Test 2: 'AAAAA' with No Plugboard Across Rotor Combos ---");
        set_no_plugs();
        for (s1 = 3'd0; s1 < 3'd5; s1++) begin
            for (s2 = 3'd0; s2 < 3'd5; s2++) begin
                for (s3 = 3'd0; s3 < 3'd5; s3++) begin
                    apply_reset(2);
                    load_config(s1, s2, s3, 5'd0, 5'd0, 5'd0);

                    exp_p1 = 5'd0;
                    exp_p2 = 5'd0;
                    exp_p3 = 5'd0;

                    for (k = 0; k < 5; k++) begin
                        golden_encrypt(s1, s2, s3, exp_p1, exp_p2, exp_p3, 5'd0, exp_out);
                        send_letter(5'd0, got_out, 1'b0);
                        if (got_out !== exp_out) begin
                            $display("[FAIL] Rotors (%0d,%0d,%0d) step %0d: got %0d, exp %0d",
                                     s1, s2, s3, k, got_out, exp_out);
                            fail_count++;
                        end else begin
                            pass_count++;
                        end
                    end
                end
            end
        end
        $display("Finished 125 rotor combinations (5^3) for 'AAAAA'.");

        // ---------------------------------------------------------------------
        // Test 3: Intermediate stage trace & reciprocity check
        // ---------------------------------------------------------------------
        $display("\n--- Test 3: Intermediate Stage Trace & Reciprocity ---");
        set_no_plugs();
        apply_reset(2);
        load_config(3'd0, 3'd1, 3'd2, 5'd3, 5'd7, 5'd12);
        p1 = 5'd3; p2 = 5'd7; p3 = 5'd12;
        golden_encrypt(3'd0, 3'd1, 3'd2, p1, p2, p3, 5'd4, exp_out); // 'E'
        send_letter(5'd4, got_out, 1'b1);
        check_cond(got_out == exp_out, "Stage-traced encryption matches golden model");

        // Reciprocity: reload same starting state, encrypt exp_out -> should get 'E' (5'd4)
        apply_reset(2);
        load_config(3'd0, 3'd1, 3'd2, 5'd3, 5'd7, 5'd12);
        send_letter(exp_out, roundtrip_out, 1'b0);
        check_cond(roundtrip_out == 5'd4, "Reciprocity check returns original letter 'E'");

        // ---------------------------------------------------------------------
        // Test 4: Plugboard - 10 cables, unused cables, and 26-letter sweep
        // ---------------------------------------------------------------------
        $display("\n--- Test 4: Plugboard (10 Cables + Unused + 26-Letter Sweep) ---");
        // 10 disjoint pairs = 20 letters swapped; 6 letters left unmapped (identity)
        cfg_plug_a[0] = 5'd0;  cfg_plug_b[0] = 5'd1;  // A<->B
        cfg_plug_a[1] = 5'd2;  cfg_plug_b[1] = 5'd3;  // C<->D
        cfg_plug_a[2] = 5'd4;  cfg_plug_b[2] = 5'd5;  // E<->F
        cfg_plug_a[3] = 5'd6;  cfg_plug_b[3] = 5'd7;  // G<->H
        cfg_plug_a[4] = 5'd8;  cfg_plug_b[4] = 5'd9;  // I<->J
        cfg_plug_a[5] = 5'd10; cfg_plug_b[5] = 5'd11; // K<->L
        cfg_plug_a[6] = 5'd12; cfg_plug_b[6] = 5'd13; // M<->N
        cfg_plug_a[7] = 5'd14; cfg_plug_b[7] = 5'd15; // O<->P
        cfg_plug_a[8] = 5'd16; cfg_plug_b[8] = 5'd17; // Q<->R
        cfg_plug_a[9] = 5'd18; cfg_plug_b[9] = 5'd19; // S<->T

        apply_reset(2);
        load_config(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0);

        check_cond(dut.plug_map[0] == 5'd1 && dut.plug_map[1] == 5'd0,
                   "Plugboard pair A<->B programmed");
        check_cond(dut.plug_map[20] == 5'd20 && dut.plug_map[25] == 5'd25,
                   "Unmapped letters U..Z remain identity");

        // Test all 26 letters one by one from fresh state
        for (i = 0; i < 26; i++) begin
            apply_reset(2);
            load_config(3'd0, 3'd1, 3'd2, 5'd0, 5'd0, 5'd0);
            exp_p1 = 5'd0; exp_p2 = 5'd0; exp_p3 = 5'd0;
            golden_encrypt(3'd0, 3'd1, 3'd2, exp_p1, exp_p2, exp_p3, logic'(i[4:0]), exp_out);
            send_letter(logic'(i[4:0]), got_out, 1'b0);
            if (got_out !== exp_out) begin
                $display("[FAIL] Plugboard letter %0d: got %0d, exp %0d", i, got_out, exp_out);
                fail_count++;
            end else begin
                pass_count++;
            end
        end

        // ---------------------------------------------------------------------
        // Test 5: Modulo-26 rollover (25 -> 0) and Double Stepping
        // ---------------------------------------------------------------------
        $display("\n--- Test 5: Modulo-26 Rollover & Double Stepping ---");
        set_no_plugs();
        apply_reset(2);
        // Slot1 = I (notch 16), Slot2 = II (notch 4), Slot3 = III
        // Start with pos1 = 25 (rollover test), pos2 = 4 (at notch), pos3 = 25 (rollover test)
        load_config(3'd0, 3'd1, 3'd2, 5'd25, 5'd4, 5'd25);

        send_letter(5'd0, got_out, 1'b0);
        check_cond(dut.pos1 == 5'd0, "pos1 rolls over 25 -> 0");
        check_cond(dut.pos2 == 5'd5, "pos2 steps from notch 4 -> 5");
        check_cond(dut.pos3 == 5'd0, "pos3 double-steps and rolls over 25 -> 0");

        // ---------------------------------------------------------------------
        // Test 6: Reset mid-run & post-config lock check
        // ---------------------------------------------------------------------
        $display("\n--- Test 6: Reset Mid-Run & Config Lock ---");
        set_no_plugs();
        apply_reset(2);
        load_config(3'd2, 3'd3, 3'd4, 5'd10, 5'd11, 5'd12);

        // Start a letter and reset halfway through ROT
        ui_in = 8'h80; // strobe high, letter 0
        @(posedge clk);
        ui_in = 8'h00;
        repeat (3) @(posedge clk);
        apply_reset(2);
        check_cond(dut.state == 2'd0 && dut.cnt == 3'd0 && dut.config_loaded == 1'b0,
                   "Mid-run reset clears state, cnt, and config_loaded");

        // Reconfigure and try sending extra byte on uio_in after config_loaded=1
        load_config(3'd0, 3'd1, 3'd2, 5'd1, 5'd2, 5'd3);
        uio_in = 8'hFF;
        repeat (3) @(posedge clk);
        check_cond(dut.pos1 == 5'd1 && dut.pos2 == 5'd2 && dut.pos3 == 5'd3,
                   "Extra uio_in activity after config_loaded does not alter positions");

        // ---------------------------------------------------------------------
        // Test 7: Invalid rotor select, invalid position, and invalid letter
        // ---------------------------------------------------------------------
        $display("\n--- Test 7: Invalid Inputs & Error Flag Checks ---");
        set_no_plugs();
        apply_reset(2);
        // slot1 = 5 (invalid), pos1 = 28 (invalid -> clamps to 0)
        load_config(3'd5, 3'd1, 3'd2, 5'd28, 5'd0, 5'd0);
        check_cond(out_config_error == 1'b1, "config_error (uo_out[5]) set for invalid rotor >= 5");
        check_cond(dut.slot1_sel == 3'd0, "Invalid rotor 5 falls back to rotor I (0)");
        check_cond(dut.pos1 == 5'd0, "Invalid position 28 clamps to 0");

        // Invalid input letter (e.g., 5'd26)
        p1 = dut.pos1; p2 = dut.pos2; p3 = dut.pos3;
        send_letter(5'd26, got_out, 1'b0);
        check_cond(got_out == 5'd26 && out_valid == 1'b1,
                   "Invalid letter 26 echoes back with valid=1");
        check_cond(dut.pos1 == p1 && dut.pos2 == p2 && dut.pos3 == p3,
                   "Rotors do not step on invalid letter 26");

        // Summary
        $display("\n==========================================");
        $display("SUMMARY: %0d PASSED, %0d FAILED", pass_count, fail_count);
        $display("==========================================\n");
        $finish;
    end

endmodule