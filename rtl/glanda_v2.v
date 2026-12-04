// Zynq-facing wrapper. All three AXI interfaces and VGA timing share FCLK0.
module glanda_v2 (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF S_AXI:M_RENDER:M_SCAN, ASSOCIATED_RESET resetn, FREQ_HZ 100800000" *)
    input wire clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 resetn RST" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME resetn, POLARITY ACTIVE_LOW" *)
    input wire resetn,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12, READ_WRITE_MODE READ_WRITE, FREQ_HZ 100800000" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
    input  wire [11:0] s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
    input  wire [2:0] s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input  wire s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input  wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input  wire [3:0] s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input  wire s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output wire [1:0] s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output wire s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input  wire s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input  wire [11:0] s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
    input  wire [2:0] s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input  wire s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output wire [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output wire [1:0] s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output wire s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input  wire s_axi_rready,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_RENDER, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 32, READ_WRITE_MODE WRITE_ONLY, FREQ_HZ 100800000" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWADDR" *)
    output wire [31:0] m_render_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWLEN" *)
    output wire [7:0] m_render_awlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWSIZE" *)
    output wire [2:0] m_render_awsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWBURST" *)
    output wire [1:0] m_render_awburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWCACHE" *)
    output wire [3:0] m_render_awcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWPROT" *)
    output wire [2:0] m_render_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWVALID" *)
    output wire m_render_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER AWREADY" *)
    input  wire m_render_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER WDATA" *)
    output wire [31:0] m_render_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER WSTRB" *)
    output wire [3:0] m_render_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER WLAST" *)
    output wire m_render_wlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER WVALID" *)
    output wire m_render_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER WREADY" *)
    input  wire m_render_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER BRESP" *)
    input  wire [1:0] m_render_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER BVALID" *)
    input  wire m_render_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_RENDER BREADY" *)
    output wire m_render_bready,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_SCAN, PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 32, READ_WRITE_MODE READ_ONLY, FREQ_HZ 100800000" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARADDR" *)
    output wire [31:0] m_scan_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARLEN" *)
    output wire [7:0] m_scan_arlen,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARSIZE" *)
    output wire [2:0] m_scan_arsize,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARBURST" *)
    output wire [1:0] m_scan_arburst,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARCACHE" *)
    output wire [3:0] m_scan_arcache,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARPROT" *)
    output wire [2:0] m_scan_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARVALID" *)
    output wire m_scan_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN ARREADY" *)
    input  wire m_scan_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN RDATA" *)
    input  wire [31:0] m_scan_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN RRESP" *)
    input  wire [1:0] m_scan_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN RLAST" *)
    input  wire m_scan_rlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN RVALID" *)
    input  wire m_scan_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 M_SCAN RREADY" *)
    output wire m_scan_rready,
    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 irq INTERRUPT" *)
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME irq, SENSITIVITY LEVEL_HIGH" *)
    output wire irq,
    output wire vga_hsync, vga_vsync,
    output wire [3:0] vga_red, vga_green, vga_blue,
    output wire hdmi_clk, hdmi_hsync, hdmi_vsync, hdmi_de,
    output wire [15:0] hdmi_data,
    inout wire hdmi_scl, hdmi_sda,
    input wire hdmi_int_n
);
    wire reset = !resetn;
    wire [31:0] render_base, scan_base, active_base;
    wire [3:0] command;
    wire [9:0] x,y,w,h;
    wire [15:0] color, pixel_color;
    wire [18:0] pixel_index;
    wire start, draw_busy, writer_busy, pixel_valid, pixel_ready, render_fault;
    wire scan_enable, active_enable, in_vblank, vblank_irq, underflow, scan_fault;
    wire hdmi_configured, hdmi_nack;
    wire [1:0] pixel_phase;
    wire pixel_odd, video_de;
    wire [31:0] rgb_pair;
    wire busy = start || draw_busy || pixel_valid || writer_busy;

    assign m_render_awlen = 8'd0;
    assign m_render_awsize = 3'd2;
    assign m_render_awburst = 2'b01;
    assign m_render_awcache = 4'b0010;
    assign m_render_awprot = 3'b000;
    assign m_render_wlast = 1'b1;
    assign m_scan_arlen = 8'd15;
    assign m_scan_arsize = 3'd2;
    assign m_scan_arburst = 2'b01;
    assign m_scan_arcache = 4'b0010;
    assign m_scan_arprot = 3'b000;

    glanda_mmio mmio (
        .clk(clk), .reset(reset),
        .awaddr(s_axi_awaddr), .awvalid(s_axi_awvalid), .awready(s_axi_awready),
        .wdata(s_axi_wdata), .wstrb(s_axi_wstrb), .wvalid(s_axi_wvalid),
        .wready(s_axi_wready), .bresp(s_axi_bresp), .bvalid(s_axi_bvalid),
        .bready(s_axi_bready), .araddr(s_axi_araddr), .arvalid(s_axi_arvalid),
        .arready(s_axi_arready), .rdata(s_axi_rdata), .rresp(s_axi_rresp),
        .rvalid(s_axi_rvalid), .rready(s_axi_rready),
        .render_base(render_base), .command(command), .x(x), .y(y), .w(w), .h(h),
        .color(color), .start(start), .busy(busy), .render_fault(render_fault),
        .scan_base(scan_base), .scan_enable(scan_enable), .active_base(active_base),
        .active_enable(active_enable), .in_vblank(in_vblank), .vblank_irq(vblank_irq),
        .underflow(underflow), .scan_fault(scan_fault), .hdmi_configured(hdmi_configured), .hdmi_nack(hdmi_nack), .irq(irq)
    );
    glanda_render render (
        .clk(clk), .reset(reset), .reg_cmd(command), .reg_x(x), .reg_y(y),
        .reg_w(w), .reg_h(h), .reg_color(color), .reg_start(start), .busy(draw_busy),
        .pixel_ready(pixel_ready), .pixel_valid(pixel_valid),
        .pixel_index(pixel_index), .pixel_color(pixel_color)
    );
    glanda_ddr_writer writer (
        .clk(clk), .reset(reset), .base(render_base), .busy(writer_busy), .fault(render_fault),
        .pixel_valid(pixel_valid), .pixel_ready(pixel_ready),
        .pixel_index(pixel_index), .pixel_color(pixel_color),
        .awaddr(m_render_awaddr), .awvalid(m_render_awvalid), .awready(m_render_awready),
        .wdata(m_render_wdata), .wstrb(m_render_wstrb), .wvalid(m_render_wvalid),
        .wready(m_render_wready), .bresp(m_render_bresp), .bvalid(m_render_bvalid),
        .bready(m_render_bready)
    );
    glanda_scanout scan (
        .clk(clk), .reset(reset), .enable(scan_enable), .frame_base(scan_base),
        .active_enable(active_enable), .active_base(active_base), .vblank_irq(vblank_irq),
        .underflow(underflow), .fault(scan_fault), .in_vblank(in_vblank),
        .hsync(vga_hsync), .vsync(vga_vsync), .rgb({vga_red,vga_green,vga_blue}),
        .rgb_pair(rgb_pair), .pixel_phase(pixel_phase), .pixel_odd(pixel_odd), .video_de(video_de),
        .araddr(m_scan_araddr), .arvalid(m_scan_arvalid), .arready(m_scan_arready),
        .rdata(m_scan_rdata), .rresp(m_scan_rresp), .rlast(m_scan_rlast),
        .rvalid(m_scan_rvalid), .rready(m_scan_rready)
    );
    glanda_hdmi_video hdmi_video (
        .clk(clk), .reset(reset), .phase(pixel_phase), .rgb_pair(rgb_pair),
        .odd(pixel_odd), .de(video_de), .hsync(vga_hsync), .vsync(vga_vsync),
        .hdmi_clk(hdmi_clk), .hdmi_de(hdmi_de), .hdmi_hsync(hdmi_hsync),
        .hdmi_vsync(hdmi_vsync), .hdmi_data(hdmi_data)
    );
    wire scl_in, sda_in, scl_low, sda_low;
`ifdef SYNTHESIS
    // Keep pad buffers explicit in the IP Integrator out-of-context netlist.
    IOBUF hdmi_scl_pad (.IO(hdmi_scl), .I(1'b0), .T(!scl_low), .O(scl_in));
    IOBUF hdmi_sda_pad (.IO(hdmi_sda), .I(1'b0), .T(!sda_low), .O(sda_in));
`else
    assign hdmi_scl = scl_low ? 1'b0 : 1'bz;
    assign hdmi_sda = sda_low ? 1'b0 : 1'bz;
    assign scl_in = hdmi_scl;
    assign sda_in = hdmi_sda;
`endif
    glanda_adv7511_init hdmi_setup (
        .clk(clk), .reset(reset), .scl(scl_in), .sda(sda_in), .int_n(hdmi_int_n),
        .scl_low(scl_low), .sda_low(sda_low),
        .configured(hdmi_configured), .nack_seen(hdmi_nack)
    );
endmodule
