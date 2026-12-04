// ADV7511 ZedBoard input: Cb:Y on even pixels and Cr:Y on odd pixels.
module glanda_hdmi_video (
    input  wire        clk, reset,
    input  wire [1:0]  phase,
    input  wire [31:0] rgb_pair,
    input  wire        odd, de, hsync, vsync,
    output reg         hdmi_clk, hdmi_de, hdmi_hsync, hdmi_vsync,
    output reg  [15:0] hdmi_data
);
    function [23:0] expand_rgb565;
        input [15:0] pixel;
        begin
            expand_rgb565 = {pixel[15:11], pixel[15:13],
                             pixel[10:5], pixel[10:9],
                             pixel[4:0], pixel[4:2]};
        end
    endfunction

    wire [23:0] first = expand_rgb565(rgb_pair[15:0]);
    wire [23:0] second = expand_rgb565(rgb_pair[31:16]);
    wire [23:0] pixel = odd ? second : first;
    wire [7:0] r = pixel[23:16];
    wire [7:0] g = pixel[15:8];
    wire [7:0] b = pixel[7:0];
    wire [8:0] rr = {1'b0,first[23:16]} + {1'b0,second[23:16]};
    wire [8:0] gg = {1'b0,first[15:8]} + {1'b0,second[15:8]};
    wire [8:0] bb = {1'b0,first[7:0]} + {1'b0,second[7:0]};

    // BT.601 limited range. Chroma is averaged across the two pixels.
    // Register channel products separately to keep the pixel path pipelined.
    reg [15:0] yr, yg, yb;
    reg signed [17:0] cr, cg, cb;
    reg staged_de, staged_hsync, staged_vsync;
    wire [16:0] y_total = {1'b0,yr} + {1'b0,yg} + {1'b0,yb} + 17'd4224;
    wire signed [17:0] c_total = cr + cg + cb + 18'sd65792;

    always @(posedge clk) begin
        if (reset) begin
            yr <= 0; yg <= 0; yb <= 0;
            cr <= 0; cg <= 0; cb <= 0;
            staged_de <= 0;
            staged_hsync <= 1;
            staged_vsync <= 1;
            hdmi_clk <= 0;
            hdmi_de <= 0;
            hdmi_hsync <= 1;
            hdmi_vsync <= 1;
            hdmi_data <= 16'h8010;
        end else begin
            case (phase)
                2'd0: begin
                    // The scanout updated the visible pixel on the previous edge.
                    hdmi_clk <= 0;
                    yr <= r * 16'd66; yg <= g * 16'd129; yb <= b * 16'd25;
                    cr <= $signed({1'b0,rr}) * (odd ? 18'sd112 : -18'sd38);
                    cg <= $signed({1'b0,gg}) * (odd ? -18'sd94 : -18'sd74);
                    cb <= $signed({1'b0,bb}) * (odd ? -18'sd18 : 18'sd112);
                    staged_de <= de;
                    staged_hsync <= hsync;
                    staged_vsync <= vsync;
                end
                2'd1: begin
                    hdmi_data <= staged_de ? {c_total[16:9], y_total[15:8]} : 16'h8010;
                    hdmi_de <= staged_de;
                    hdmi_hsync <= staged_hsync;
                    hdmi_vsync <= staged_vsync;
                end
                // Data/sync launched a full fabric cycle before this rising edge.
                2'd2: hdmi_clk <= 1;
                default: ;
            endcase
        end
    end
endmodule
