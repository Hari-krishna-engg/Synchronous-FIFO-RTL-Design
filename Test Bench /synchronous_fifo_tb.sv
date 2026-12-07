`timescale 1ns/1ps

module synchronous_fifo_tb;

    localparam DATA_WIDTH = 8;
    localparam DEPTH      = 16;
    localparam CLK_PERIOD = 10;

    logic                  clk;
    logic                  rst_n;
    logic                  wr_en;
    logic [DATA_WIDTH-1:0] wr_data;
    logic                  rd_en;
    logic [DATA_WIDTH-1:0] rd_data;
    logic                  full;
    logic                  empty;

    // Golden reference model
    logic [DATA_WIDTH-1:0] ref_q[$];
    int error_count;

    synchronous_fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(DEPTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(wr_en),
        .wr_data(wr_data),
        .rd_en(rd_en),
        .rd_data(rd_data),
        .full(full),
        .empty(empty)
    );

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    task automatic check_flags(input string tag);
        bit exp_empty = (ref_q.size() == 0);
        bit exp_full  = (ref_q.size() == DEPTH);

        if (empty !== exp_empty) begin
            $error("[%0t] %s: empty mismatch (got=%0b, exp=%0b)", $time, tag, empty, exp_empty);
            error_count++;
        end
        if (full !== exp_full) begin
            $error("[%0t] %s: full mismatch (got=%0b, exp=%0b)", $time, tag, full, exp_full);
            error_count++;
        end
    endtask

    task automatic do_write(input logic [DATA_WIDTH-1:0] data);
        @(negedge clk);
        wr_en   = 1'b1;
        wr_data = data;
        @(posedge clk);
        if (!full) begin
            ref_q.push_back(data);
        end
        @(negedge clk);
        wr_en   = 1'b0;
        wr_data = '0;
        check_flags("after write");
    endtask

    task automatic do_read();
        logic [DATA_WIDTH-1:0] exp_data;
        bit should_pop = !empty;

        if (should_pop) begin
            exp_data = ref_q.pop_front();
        end

        @(negedge clk);
        rd_en = 1'b1;
        @(posedge clk);
        @(negedge clk);
        rd_en = 1'b0;

        if (should_pop) begin
            #1; // Allow registered rd_data update to settle
            if (rd_data !== exp_data) begin
                $error("[%0t] Data mismatch: got=0x%0h, exp=0x%0h", $time, rd_data, exp_data);
                error_count++;
            end
        end
        check_flags("after read");
    endtask

    initial begin
        $dumpfile("results/waveforms/synchronous_fifo.vcd");
        $dumpvars(0, synchronous_fifo_tb);

        error_count = 0;
        rst_n       = 1'b0;
        wr_en       = 1'b0;
        wr_data     = '0;
        rd_en       = 1'b0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        check_flags("after reset");

        // 1. Test underflow protection
        do_read();

        // 2. Fill FIFO to FULL and test overflow protection
        for (int i = 0; i < DEPTH + 2; i++) begin
            do_write(8'h10 + i[7:0]);
        end

        // 3. Drain FIFO to EMPTY
        for (int i = 0; i < DEPTH + 2; i++) begin
            do_read();
        end

        // 4. Simultaneous read & write stress test
        for (int i = 0; i < 40; i++) begin
            bit do_w = ($urandom_range(0, 1) == 1);
            bit do_r = ($urandom_range(0, 1) == 1);
            logic [DATA_WIDTH-1:0] w_val = $urandom();
            logic [DATA_WIDTH-1:0] exp_r;
            bit popped = 1'b0;

            if (do_r && !empty) begin
                exp_r = ref_q.pop_front();
                popped = 1'b1;
            end

            @(negedge clk);
            wr_en   = do_w;
            wr_data = w_val;
            rd_en   = do_r;

            @(posedge clk);
            if (do_w && !full) begin
                ref_q.push_back(w_val);
            end

            @(negedge clk);
            wr_en = 1'b0;
            rd_en = 1'b0;

            if (popped) begin
                #1;
                if (rd_data !== exp_r) begin
                    $error("[%0t] Stress read mismatch: got=0x%0h, exp=0x%0h", $time, rd_data, exp_r);
                    error_count++;
                end
            end
            check_flags("stress step");
        end

        repeat (2) @(posedge clk);
        if (error_count == 0) begin
            $display("TEST PASSED: All synchronous FIFO checks succeeded.");
        end else begin
            $fatal(1, "TEST FAILED: %0d errors detected.", error_count);
        end
        $finish;
    end

endmodule
