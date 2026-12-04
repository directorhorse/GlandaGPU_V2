module glanda_v2_tb;
    reg clk = 0;
    reg resetn = 0;
    always #5 clk = !clk;
    reg  [11:0] s_axi_awaddr = 0;
    reg  [2:0] s_axi_awprot = 0;
    reg  s_axi_awvalid = 0;
    wire s_axi_awready;
    reg  [31:0] s_axi_wdata = 0;
    reg  [3:0] s_axi_wstrb = 0;
    reg  s_axi_wvalid = 0;
    wire s_axi_wready;
    wire [1:0] s_axi_bresp;
    wire s_axi_bvalid;
    reg  s_axi_bready = 0;
    reg  [11:0] s_axi_araddr = 0;
    reg  [2:0] s_axi_arprot = 0;
    reg  s_axi_arvalid = 0;
    wire s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;
    wire s_axi_rvalid;
    reg  s_axi_rready = 0;
    wire [31:0] m_render_awaddr;
    wire [7:0] m_render_awlen;
    wire [2:0] m_render_awsize;
    wire [1:0] m_render_awburst;
    wire [3:0] m_render_awcache;
    wire [2:0] m_render_awprot;
    wire m_render_awvalid;
    reg  m_render_awready = 0;
    wire [31:0] m_render_wdata;
    wire [3:0] m_render_wstrb;
    wire m_render_wlast;
    wire m_render_wvalid;
    reg  m_render_wready = 0;
    reg  [1:0] m_render_bresp = 0;
    reg  m_render_bvalid = 0;
    wire m_render_bready;
    wire [31:0] m_scan_araddr;
    wire [7:0] m_scan_arlen;
    wire [2:0] m_scan_arsize;
    wire [1:0] m_scan_arburst;
    wire [3:0] m_scan_arcache;
    wire [2:0] m_scan_arprot;
    wire m_scan_arvalid;
    reg  m_scan_arready = 0;
    reg  [31:0] m_scan_rdata = 0;
    reg  [1:0] m_scan_rresp = 0;
    reg  m_scan_rlast = 0;
    reg  m_scan_rvalid = 0;
    wire m_scan_rready;
    wire irq, vga_hsync, vga_vsync;
    wire [3:0] vga_red, vga_green, vga_blue;
    wire hdmi_clk, hdmi_hsync, hdmi_vsync, hdmi_de;
    wire [15:0] hdmi_data;
    tri1 hdmi_scl, hdmi_sda, hdmi_int_n;
    glanda_v2 dut(.*);

    localparam [31:0] BASE0=32'h1f000000, BASE1=32'h1f100000;
    localparam WORDS=153600;
    reg [31:0] memory [0:524287];
    integer cycle = 0;
    integer writes = 0;
    integer writes_before;
    integer read_index = 0;
    integer beats = 0;
    reg aw_seen = 0, w_seen = 0;
    reg [31:0] dst, data;
    reg [3:0] strobe;
    integer lane;
    integer i;
    reg [31:0] value;

    always @(negedge clk) begin
        m_render_awready = resetn && !aw_seen && cycle % 5 == 2;
        m_render_wready = resetn && !w_seen && cycle % 4 == 1;
        m_scan_arready = resetn && beats == 0 && cycle % 5 != 3;
    end

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (m_render_awvalid && m_render_awready) begin
            if (m_render_awaddr < BASE0 || m_render_awaddr >= BASE0+614400 ||
                m_render_awsize != 2 || m_render_awlen != 0 ||
                m_render_awaddr[1:0] != 0) $fatal(1,"invalid AW");
            aw_seen <= 1;
            dst <= (m_render_awaddr-BASE0)>>2;
        end
        if (m_render_wvalid && m_render_wready) begin
            if (!m_render_wlast || (m_render_wstrb != 4'h3 && m_render_wstrb != 4'hc))
                $fatal(1,"invalid W");
            w_seen <= 1;
            data <= m_render_wdata;
            strobe <= m_render_wstrb;
        end
        if (m_render_bvalid && m_render_bready) m_render_bvalid <= 0;
        if (aw_seen && w_seen && cycle % 7 == 2) begin
            for (lane=0; lane<4; lane=lane+1)
                if (strobe[lane]) memory[dst][8*lane+:8] <= data[8*lane+:8];
            m_render_bvalid <= 1;
            aw_seen <= 0;
            w_seen <= 0;
            writes <= writes+1;
        end

        if (m_scan_arvalid && m_scan_arready) begin
            if (m_scan_araddr[5:0] != 0 || m_scan_arlen != 15 || m_scan_arsize != 2 ||
                !((m_scan_araddr >= BASE0 && m_scan_araddr < BASE0+614400) ||
                  (m_scan_araddr >= BASE1 && m_scan_araddr < BASE1+614400)))
                $fatal(1,"invalid scan address %h",m_scan_araddr);
            read_index <= (m_scan_araddr-BASE0)>>2;
            beats <= 16;
        end
        if (m_scan_rvalid && m_scan_rready) begin
            m_scan_rvalid <= 0;
            beats <= beats-1;
            read_index <= read_index+1;
        end
        if (beats != 0 && !m_scan_rvalid && cycle % 5 != 1) begin
            m_scan_rdata <= memory[read_index];
            m_scan_rvalid <= 1;
            m_scan_rlast <= beats == 1;
        end
    end

    task aw(input [11:0] addr);
        begin
            @(negedge clk); s_axi_awaddr=addr; s_axi_awvalid=1;
            do @(posedge clk); while (!s_axi_awready);
            @(negedge clk); s_axi_awvalid=0;
        end
    endtask
    task wd(input [31:0] data_in, input [3:0] mask);
        begin
            @(negedge clk); s_axi_wdata=data_in; s_axi_wstrb=mask; s_axi_wvalid=1;
            do @(posedge clk); while (!s_axi_wready);
            @(negedge clk); s_axi_wvalid=0;
        end
    endtask
    task wr(input [11:0] addr,input [31:0] data_in,input [3:0] mask,input [1:0] response);
        begin
            if (addr[2]) begin wd(data_in,mask); repeat(2) @(negedge clk); aw(addr); end
            else begin aw(addr); repeat(2) @(negedge clk); wd(data_in,mask); end
            wait(s_axi_bvalid);
            repeat (3) begin
                @(negedge clk);
                if (!s_axi_bvalid || s_axi_bresp != response) $fatal(1,"B at %h",addr);
            end
            s_axi_bready=1;
            @(negedge clk); s_axi_bready=0;
        end
    endtask
    task rd(input [11:0] addr,output reg [31:0] result);
        begin
            @(negedge clk); s_axi_araddr=addr; s_axi_arvalid=1;
            do @(posedge clk); while (!s_axi_arready);
            @(negedge clk); s_axi_arvalid=0;
            wait(s_axi_rvalid);
            @(negedge clk);
            if (s_axi_rresp != 0) $fatal(1,"R error");
            result=s_axi_rdata;
            s_axi_rready=1;
            @(negedge clk); s_axi_rready=0;
        end
    endtask
    task draw_wait(input integer count);
        begin
            wait(!dut.busy);
            repeat (2) @(negedge clk);
            if (writes != count || m_render_bvalid || aw_seen || w_seen)
                $fatal(1,"GPU idle before all writes completed: got %d expected %d",writes,count);
        end
    endtask
    task screen_pixel(input [9:0] xx,yy,input [15:0] expected);
        integer expected_y, r, g, b;
        reg [11:0] expected_vga;
        reg expected_hsync, expected_vsync;
        begin
            wait(dut.scan.x==xx && dut.scan.y==yy && dut.scan.tick);
            @(posedge clk); #1;
            expected_vga = {expected[15:12], expected[10:7], expected[4:1]};
            if ({vga_red,vga_green,vga_blue} !== expected_vga)
                $fatal(1,"VGA pixel (%d,%d) is %h, expected %h",xx,yy,{vga_red,vga_green,vga_blue},expected_vga);
            expected_hsync = vga_hsync;
            expected_vsync = vga_vsync;
            r = {expected[15:11], expected[15:13]};
            g = {expected[10:5], expected[10:9]};
            b = {expected[4:0], expected[4:2]};
            expected_y = ((66*r + 129*g + 25*b + 128) >> 8) + 16;
            @(posedge hdmi_clk); #1;
            if (hdmi_hsync !== expected_hsync || hdmi_vsync !== expected_vsync ||
                hdmi_de !== (xx < 640 && yy < 480) || hdmi_data[7:0] !== expected_y[7:0])
                $fatal(1,"HDMI and VGA do not match at pixel (%d,%d)",xx,yy);
        end
    endtask

    initial begin
        for(i=0;i<WORDS;i=i+1) begin
            memory[i]=32'hffffeeee;
            memory[262144+i]=32'had4202bb;
        end
        repeat(5) @(negedge clk);
        resetn=1;
        rd('h020,value);
        if(value!==32'h474c0003) $fatal(1,"ABI");
        wr('h004,'h11,'hf,2);
        wr('h01c,BASE0,'hf,0);
        wr('h018,1,'hf,0);
        wr('h010,'hffff00b4,'h1,0);
        wr('h010,'hffff18ff,'h2,0);
        rd('h010,value);
        if (value !== 32'h000018b4) $fatal(1,"RGB565 color WSTRB");
        wr('h004,'h11,'hf,0);
        wr('h01c,BASE1,'hf,2);
        draw_wait(307200);
        for (i=0;i<WORDS;i=i+1)
            if(memory[i]!==32'h18b418b4) $fatal(1,"clear word %d is %h",i,memory[i]);
        if(!irq) $fatal(1,"completion IRQ");
        wr('h014,1,'h1,0);
        if(irq) $fatal(1,"W1C");

        wr('h008,(478<<16)|638,'hf,0);
        wr('h00c,(4<<16)|4,'hf,0);
        wr('h010,'hae77,'h3,0);
        wr('h004,'h12,'hf,0);
        draw_wait(307204);
        if(memory[478*320+319]!==32'hae77ae77 || memory[479*320+319]!==32'hae77ae77)
            $fatal(1,"clipped rectangle");
        wr('h00c,0,'hf,0);
        wr('h004,'h12,'hf,0);
        draw_wait(307204);

        wr('h008,(2<<16)|4,'hf,0);
        wr('h00c,(2<<16)|1,'hf,0);
        wr('h010,'hfa20,'h3,0);
        wr('h004,'h13,'hf,0);
        draw_wait(307208);
        if(memory[640]!==32'hfa2018b4 || memory[641]!==32'hfa20fa20 ||
           memory[642]!==32'h18b4fa20) $fatal(1,"reversed line");

        wr('h104,BASE0+4,'hf,0);
        wr('h100,1,'hf,2);
        wr('h104,BASE0,'hf,0);
        wr('h100,1,'hf,0);
        wait(dut.active_enable);
        screen_pixel(0,0,16'h18b4);
        screen_pixel(0,2,16'h18b4);
        screen_pixel(1,2,16'hfa20);
        screen_pixel(4,2,16'hfa20);
        screen_pixel(639,478,16'hae77);
        screen_pixel(640,478,16'h0000);
        wr('h104,BASE1,'hf,0);
        rd('h108,value);
        if(value!==BASE0) $fatal(1,"mid-frame flip");
        wait(dut.active_base==BASE1);
        screen_pixel(0,0,16'h02bb);
        screen_pixel(1,0,16'had42);
        rd('h014,value);
        if(value[4:2]!=0 || !value[1]) $fatal(1,"unexpected scan status %h",value);
        $display("PASS: AXI4-Lite stalls/WSTRB, all clear pixels, clipping, line, DDR bursts, VGA and page flip");
        $finish;
    end

    initial begin
        #120000000;
        $fatal(1,"timeout");
    end
endmodule
