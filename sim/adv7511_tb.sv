module adv7511_tb;
    reg clk = 0, reset = 1;
    always #5 clk = !clk;
    reg int_n = 1;
    tri1 scl, sda;
    wire configured, nack_seen, scl_low, sda_low;
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;
    reg ack_low = 0;
    assign sda = ack_low ? 1'b0 : 1'bz;
    reg [7:0] registers [0:255];

    glanda_adv7511_init #(.TICK_CYCLES(5), .SETTLE_TICKS(3)) dut(
        .clk(clk), .reset(reset), .scl(scl), .sda(sda), .int_n(int_n),
        .scl_low(scl_low), .sda_low(sda_low), .configured(configured), .nack_seen(nack_seen)
    );

    task start_condition;
        begin
            do @(negedge sda); while (scl !== 1'b1);
        end
    endtask
    task stop_condition;
        begin
            do @(posedge sda); while (scl !== 1'b1);
        end
    endtask
    task rx_byte(output reg [7:0] value, input bit acknowledge);
        integer i;
        begin
            for (i=7;i>=0;i=i-1) begin
                @(posedge scl); #1; value[i]=sda;
            end
            @(negedge scl); #1; ack_low=acknowledge;
            @(posedge scl); #1;
            if (sda !== !acknowledge) $fatal(1,"bad SDA during ACK bit");
            @(negedge scl); #1; ack_low=0;
        end
    endtask
    task transaction;
        reg [7:0] address, reg_index, value;
        begin
            start_condition();
            rx_byte(address,1);
            rx_byte(reg_index,1);
            rx_byte(value,1);
            stop_condition();
            if (address != 8'h72) $fatal(1,"incorrect ADV7511 bus address");
            registers[reg_index]=value;
        end
    endtask
    task check_registers;
        begin
            if (registers['h41]!==8'h10 || registers['h15]!==8'h01 ||
                registers['h16]!==8'h38 || registers['h48]!==8'h08 ||
                registers['h18]!==8'hc7 || registers['h1a]!==8'h04 ||
                registers['haf]!==8'h06 || registers['h44]!==8'h10 ||
                registers['h58]!==8'h01 ||
                registers['h96]!==8'hff)
                $fatal(1,"ADV7511 final programming mismatch");
        end
    endtask
    reg [7:0] addr;
    initial begin
        repeat(6) @(negedge clk); reset=0;
        start_condition();
        rx_byte(addr,0); // First power-up access fails, then chip starts responding.
        stop_condition();
        wait(nack_seen);
        repeat (66) transaction();
        wait(configured);
        if (nack_seen) $fatal(1,"NACK status never cleared");
        check_registers();
        int_n=0;
        wait(!configured);
        int_n=1;
        repeat (66) transaction();
        wait(configured);
        check_registers();
        $display("PASS: ADV7511 open-drain transactions, NACK retry, RGB HDMI setup and HPD reinit");
        $finish;
    end
    initial begin
        #2500000;
        $fatal(1,"ADV7511 I2C test timeout");
    end
endmodule
