// Fixed-mode ADV7511 setup over the board's open-drain HDMI control bus.
module glanda_adv7511_init #(
    parameter integer TICK_CYCLES = 252,
    parameter integer SETTLE_TICKS = 20000
) (
    input  wire clk, reset,
    input  wire scl, sda,
    output reg  scl_low, sda_low,
    input  wire int_n,
    output reg  configured, nack_seen
);
    localparam [4:0] SETTLE=0, START=1, BIT_LOW=2, BIT_RISE=3,
                     BIT_HIGH=4, BIT_FALL=5, ACK_LOW=6, ACK_RISE=7,
                     ACK_HIGH=8, ACK_FALL=9, STOP_LOW=10, STOP_RISE=11,
                     STOP_HIGH=12, STOP_RELEASE=13, GAP=14, NEXT=15, READY=16, START_FALL=17;
    localparam [6:0] LAST_REGISTER = 7'd65;
    localparam [9:0] BUS_TIMEOUT_TICKS = 10'd1000;
    localparam integer DIV_WIDTH = $clog2(TICK_CYCLES > 1 ? TICK_CYCLES : 2);
    localparam integer DELAY_WIDTH = $clog2(SETTLE_TICKS > 1 ? SETTLE_TICKS : 2);
    localparam [DIV_WIDTH-1:0] TICK_LAST = TICK_CYCLES - 1;
    localparam [DELAY_WIDTH-1:0] DELAY_LAST = SETTLE_TICKS - 1;

    (* ASYNC_REG = "TRUE" *) reg [1:0] sda_sync, scl_sync, int_sync;
    reg [DIV_WIDTH-1:0] divisor;
    reg [DELAY_WIDTH-1:0] delay_ticks;
    reg [9:0] wait_ticks;
    reg [4:0] state;
    reg [6:0] index;
    reg [1:0] byte_index;
    reg [2:0] bit_index;
    reg failed;
    reg [15:0] entry;
    wire [7:0] tx_byte = byte_index == 0 ? 8'h72 :
                        byte_index == 1 ? entry[15:8] : entry[7:0];

    wire wait_scl = state == BIT_HIGH || state == ACK_HIGH || state == STOP_HIGH;

    // ZedBoard link format and ADI recommended register values. The
    // 16-bit bus uses Cb/Y and Cr/Y. The transmitter outputs RGB HDMI.
    always @* begin
        case (index)
            7'd0: entry = 16'hd6c0; // Use fixed transmitter mode even before a monitor is connected.
            7'd1: entry = 16'h4110; // Power up.
            7'd2: entry = 16'h9803; // ADI fixed values.
            7'd3: entry = 16'h9ae0;
            7'd4: entry = 16'h9c30;
            7'd5: entry = 16'h9d61;
            7'd6: entry = 16'ha2a4;
            7'd7: entry = 16'ha3a4;
            7'd8: entry = 16'he0d0;
            7'd9: entry = 16'hf900;
            7'd10: entry = 16'hd6c0;
            7'd11: entry = 16'h1501; // 16-bit YCbCr 4:2:2, separate sync, single data rate.
            7'd12: entry = 16'h1638; // Input style 1, 8 bpc; output RGB 4:4:4.
            7'd13: entry = 16'h4808; // Right-justified input; board uses D[23:8].
            7'd14: entry = 16'hba60; // Nominal input clock delay.
            7'd15: entry = 16'h4000;
            7'd16: entry = 16'h4400;
            7'd17: entry = 16'h1a20; // Hold CSC coefficients until all are written.
            7'd18: entry = 16'h1807;
            7'd19: entry = 16'h1934;
            7'd20: entry = 16'h1a24;
            7'd21: entry = 16'h1bad;
            7'd22: entry = 16'h1c00;
            7'd23: entry = 16'h1d00;
            7'd24: entry = 16'h1e1c;
            7'd25: entry = 16'h1f1b;
            7'd26: entry = 16'h201d;
            7'd27: entry = 16'h21dc;
            7'd28: entry = 16'h2204;
            7'd29: entry = 16'h23ad;
            7'd30: entry = 16'h241f;
            7'd31: entry = 16'h2524;
            7'd32: entry = 16'h2601;
            7'd33: entry = 16'h2735;
            7'd34: entry = 16'h2800;
            7'd35: entry = 16'h2900;
            7'd36: entry = 16'h2a04;
            7'd37: entry = 16'h2bad;
            7'd38: entry = 16'h2c08;
            7'd39: entry = 16'h2d7c;
            7'd40: entry = 16'h2e1b;
            7'd41: entry = 16'h2f77;
            7'd42: entry = 16'h18c7; // Enable YCbCr-to-RGB CSC, scale ×4.
            7'd43: entry = 16'h1a04; // Latch CSC.
            7'd44: entry = 16'haf06; // HDMI signalling, no HDCP.
            7'd45: entry = 16'h5202;
            7'd46: entry = 16'h530d;
            7'd47: entry = 16'h543c; // AVI checksum for the following payload.
            7'd48: entry = 16'h5512; // RGB, active format valid, underscan.
            7'd49: entry = 16'h5618; // 4:3 with matching active area.
            7'd50: entry = 16'h5708; // Full-range RGB.
            7'd51: entry = 16'h5801; // 640×480p mode (VIC 1).
            7'd52: entry = 16'h5900;
            7'd53: entry = 16'h5a00;
            7'd54: entry = 16'h5b00;
            7'd55: entry = 16'h5c00;
            7'd56: entry = 16'h5d00;
            7'd57: entry = 16'h5e00;
            7'd58: entry = 16'h5f00;
            7'd59: entry = 16'h6000;
            7'd60: entry = 16'h6100;
            7'd61: entry = 16'h4410; // Enable AVI infoframes only.
            7'd62: entry = 16'h9480; // Enable HPD interrupt.
            7'd63: entry = 16'h9500;
            7'd64: entry = 16'h96ff;
            7'd65: entry = 16'h97ff;
            default: entry = 16'h0000;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            sda_sync <= 2'b11; scl_sync <= 2'b11; int_sync <= 2'b11;
            divisor <= 0;
        end else begin
            sda_sync <= {sda_sync[0], sda};
            scl_sync <= {scl_sync[0], scl};
            int_sync <= {int_sync[0], int_n};
            divisor <= divisor == TICK_LAST ? 0 : divisor + 1'b1;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= SETTLE;
            delay_ticks <= 0;
            wait_ticks <= 0;
            index <= 0;
            byte_index <= 0;
            bit_index <= 7;
            failed <= 0;
            scl_low <= 0;
            sda_low <= 0;
            configured <= 0;
            nack_seen <= 0;
        end else if (divisor == TICK_LAST) begin
            if (wait_scl && !scl_sync[1]) wait_ticks <= wait_ticks + 1'b1;
            else wait_ticks <= 0;
            if (wait_scl && !scl_sync[1] && wait_ticks == BUS_TIMEOUT_TICKS) begin
                state <= SETTLE;
                wait_ticks <= 0;
                delay_ticks <= 0;
                index <= 0;
                scl_low <= 0;
                sda_low <= 0;
                nack_seen <= 1;
            end else case (state)
                SETTLE: if (delay_ticks == DELAY_LAST) begin
                    delay_ticks <= 0;
                    state <= START;
                end else delay_ticks <= delay_ticks + 1'b1;
                START: if (scl_sync[1] && sda_sync[1]) begin
                    sda_low <= 1;
                    byte_index <= 0;
                    bit_index <= 7;
                    failed <= 0;
                    state <= START_FALL;
                end
                START_FALL: begin scl_low <= 1; state <= BIT_LOW; end
                BIT_LOW: begin
                    scl_low <= 1;
                    sda_low <= !tx_byte[bit_index];
                    state <= BIT_RISE;
                end
                BIT_RISE: begin scl_low <= 0; state <= BIT_HIGH; end
                BIT_HIGH: if (scl_sync[1]) state <= BIT_FALL;
                BIT_FALL: begin
                    scl_low <= 1;
                    if (bit_index == 0) state <= ACK_LOW;
                    else begin
                        bit_index <= bit_index - 1'b1;
                        state <= BIT_LOW;
                    end
                end
                ACK_LOW: begin sda_low <= 0; state <= ACK_RISE; end
                ACK_RISE: begin scl_low <= 0; state <= ACK_HIGH; end
                ACK_HIGH: if (scl_sync[1]) begin
                    failed <= sda_sync[1];
                    state <= ACK_FALL;
                end
                ACK_FALL: begin
                    scl_low <= 1;
                    if (failed || byte_index == 2) state <= STOP_LOW;
                    else begin
                        byte_index <= byte_index + 1'b1;
                        bit_index <= 7;
                        state <= BIT_LOW;
                    end
                end
                STOP_LOW: begin sda_low <= 1; state <= STOP_RISE; end
                STOP_RISE: begin scl_low <= 0; state <= STOP_HIGH; end
                STOP_HIGH: if (scl_sync[1]) state <= STOP_RELEASE;
                STOP_RELEASE: begin sda_low <= 0; state <= GAP; end
                GAP: state <= NEXT;
                NEXT: if (failed) begin
                    nack_seen <= 1;
                    index <= 0;
                    state <= SETTLE;
                end else if (index == LAST_REGISTER) begin
                    configured <= 1;
                    nack_seen <= 0;
                    state <= READY;
                end else begin
                    index <= index + 1'b1;
                    state <= START;
                end
                // HPD events can reset transmitter registers. Reapply the
                // whole fixed sequence, which clears its interrupt at the end.
                READY: if (!int_sync[1]) begin
                    configured <= 0;
                    index <= 0;
                    state <= SETTLE;
                end
                default: state <= SETTLE;
            endcase
        end
    end
endmodule
