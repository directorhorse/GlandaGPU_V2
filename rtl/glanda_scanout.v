// Independent 640x480 scanout. Only two lines reside in PL RAM.
module glanda_scanout (
    input  wire        clk, reset,
    input  wire        enable,
    input  wire [31:0] frame_base,
    output reg         active_enable,
    output reg  [31:0] active_base,
    output reg         vblank_irq, underflow, fault,
    output wire        in_vblank,
    output reg         hsync, vsync,
    output wire [11:0] rgb,
    output wire [31:0] rgb_pair,
    output wire [1:0]  pixel_phase,
    output wire        pixel_odd,
    output reg         video_de,
    output reg  [31:0] araddr,
    output wire        arvalid,
    input  wire        arready,
    input  wire [31:0] rdata,
    input  wire [1:0]  rresp,
    input  wire        rvalid, rlast,
    output wire        rready
);
    localparam H_ACTIVE=10'd640, H_TOTAL=10'd800;
    localparam V_ACTIVE=10'd480, V_TOTAL=10'd525;
    localparam IDLE=2'd0, READ_ADDR=2'd1, READ_DATA=2'd2;
    localparam WORDS_PER_LINE=9'd320, BURST_WORDS=5'd16;
    reg [1:0] divider;
    reg [9:0] x, y;
    wire tick = divider == 2'd3;
    wire line_start = tick && x == 0;
    wire frame_commit = line_start && y == V_TOTAL-1'b1;
    assign in_vblank = y >= V_ACTIVE;

    reg [1:0] state;
    reg [9:0] dma_line;
    reg [8:0] word_index;
    reg [4:0] burst_index;
    reg bad_line, discard_line;
    reg [1:0] bank_valid;
    reg [9:0] bank_tag0, bank_tag1;
    wire displayed_bank = y[0];
    wire line_available = bank_valid[displayed_bank] &&
                          (displayed_bank ? bank_tag1 : bank_tag0) == y;
    reg current_line_ok, visible, high_half;
    reg [31:0] scan_word;
    (* ram_style = "block" *) reg [31:0] lines [0:1023];

    assign arvalid = state == READ_ADDR;
    assign rready = state == READ_DATA;
    assign pixel_phase = divider;
    assign pixel_odd = high_half;
    assign rgb_pair = visible ? scan_word : 32'b0;
    wire [15:0] vga_pixel = high_half ? rgb_pair[31:16] : rgb_pair[15:0];
    // The board has four resistor-DAC bits for each VGA channel.
    assign rgb = {vga_pixel[15:12], vga_pixel[10:7], vga_pixel[4:1]};
    wire take_read = rvalid && rready;
    wire last_expected = burst_index == BURST_WORDS-1'b1;

    always @(posedge clk) begin
        if (take_read && burst_index < BURST_WORDS && word_index < WORDS_PER_LINE)
            lines[{dma_line[0], word_index}] <= rdata;
        if (tick)
            scan_word <= lines[{displayed_bank, x[9:1]}];
    end

    wire next_visible_line = line_start && y < V_ACTIVE-1'b1;
    wire [9:0] next_line = y + 10'd1;
    wire [31:0] next_offset = ({22'b0, next_line} << 10) +
                               ({22'b0, next_line} << 8);
    always @(posedge clk) begin
        if (reset) begin
            divider <= 0;
            x <= 0;
            y <= V_TOTAL-1'b1;
            active_enable <= 0;
            active_base <= 0;
            state <= IDLE;
            araddr <= 0;
            dma_line <= 0;
            word_index <= 0;
            burst_index <= 0;
            bad_line <= 0;
            discard_line <= 0;
            bank_valid <= 0;
            bank_tag0 <= 0;
            bank_tag1 <= 0;
            current_line_ok <= 0;
            video_de <= 0;
            visible <= 0;
            high_half <= 0;
            hsync <= 1;
            vsync <= 1;
            vblank_irq <= 0;
            underflow <= 0;
            fault <= 0;
        end else begin
            divider <= divider + 1'b1;
            vblank_irq <= line_start && y == V_ACTIVE;
            underflow <= line_start && y < V_ACTIVE && active_enable && !line_available;
            fault <= 0;

            if (tick) begin
                if (x == H_TOTAL-1'b1) begin
                    x <= 0;
                    y <= (y == V_TOTAL-1'b1) ? 10'd0 : y + 1'b1;
                end else x <= x + 1'b1;
                hsync <= !(x >= 10'd656 && x < 10'd752);
                vsync <= !(y >= 10'd490 && y < 10'd492);
                high_half <= x[0];
                video_de <= x < H_ACTIVE && y < V_ACTIVE;
                if (x == 0) current_line_ok <= line_available;
                visible <= active_enable && x < H_ACTIVE && y < V_ACTIVE &&
                           ((x == 0) ? line_available : current_line_ok);
            end

            case (state)
                IDLE: if ((frame_commit && enable) || (next_visible_line && active_enable)) begin
                    dma_line <= frame_commit ? 10'd0 : next_line;
                    araddr <= frame_commit ? frame_base : active_base + next_offset;
                    bank_valid[frame_commit ? 1'b0 : next_line[0]] <= 0;
                    word_index <= 0;
                    burst_index <= 0;
                    bad_line <= 0;
                    discard_line <= 0;
                    state <= READ_ADDR;
                end
                READ_ADDR: if (arready) state <= READ_DATA;
                READ_DATA: if (take_read) begin
                    if (word_index < WORDS_PER_LINE && burst_index < BURST_WORDS)
                        word_index <= word_index + 1'b1;
                    if (burst_index < BURST_WORDS)
                        burst_index <= burst_index + 1'b1;
                    if (|rresp || rlast != last_expected) begin
                        bad_line <= 1;
                        fault <= 1;
                    end
                    if (rlast) begin
                        if (discard_line || bad_line || |rresp || !last_expected) begin
                            state <= IDLE;
                        end else if (word_index == WORDS_PER_LINE-1'b1) begin
                            bank_valid[dma_line[0]] <= 1;
                            if (dma_line[0]) bank_tag1 <= dma_line;
                            else bank_tag0 <= dma_line;
                            state <= IDLE;
                        end else begin
                            araddr <= araddr + 32'd64;
                            burst_index <= 0;
                            state <= READ_ADDR;
                        end
                    end
                end
                default: state <= IDLE;
            endcase

            if (frame_commit) begin
                active_enable <= enable;
                active_base <= frame_base;
                bank_valid <= 0;
                if (state != IDLE) discard_line <= 1;
            end
        end
    end
endmodule
