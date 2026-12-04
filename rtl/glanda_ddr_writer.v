// One outstanding write. Completion includes the AXI B response.
module glanda_ddr_writer (
    input  wire        clk, reset,
    input  wire [31:0] base,
    input  wire        pixel_valid,
    output wire        pixel_ready,
    input  wire [18:0] pixel_index,
    input  wire [11:0] pixel_color,
    output wire        busy,
    output reg         fault,
    output reg  [31:0] awaddr,
    output reg         awvalid,
    input  wire        awready,
    output reg  [31:0] wdata,
    output reg  [3:0]  wstrb,
    output reg         wvalid,
    input  wire        wready,
    input  wire [1:0]  bresp,
    input  wire        bvalid,
    output wire        bready
);
    reg pending;
    assign busy = pending;
    assign pixel_ready = !pending;
    assign bready = pending && !awvalid && !wvalid;

    always @(posedge clk) begin
        if (reset) begin
            pending <= 0;
            awvalid <= 0;
            wvalid <= 0;
            awaddr <= 0;
            wdata <= 0;
            wstrb <= 0;
            fault <= 0;
        end else begin
            fault <= 0;
            if (pixel_valid && pixel_ready) begin
                pending <= 1;
                awaddr <= base + {12'b0, pixel_index[18:1], 2'b00};
                awvalid <= 1;
                wdata <= {4'b0, pixel_color, 4'b0, pixel_color};
                wstrb <= pixel_index[0] ? 4'b1100 : 4'b0011;
                wvalid <= 1;
            end
            if (awvalid && awready) awvalid <= 0;
            if (wvalid && wready) wvalid <= 0;
            if (bvalid && bready) begin
                pending <= 0;
                fault <= |bresp;
            end
        end
    end
endmodule
