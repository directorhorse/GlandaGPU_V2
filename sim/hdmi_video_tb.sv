module hdmi_video_tb;
    reg clk=0, reset=1;
    always #5 clk=~clk;
    reg [1:0] phase=0;
    always @(posedge clk) phase <= reset ? 0 : phase+1'b1;
    reg [31:0] rgb_pair=0;
    reg odd=0,de=0,hsync=1,vsync=1;
    wire hdmi_clk,hdmi_de,hdmi_hsync,hdmi_vsync;
    wire [15:0] hdmi_data;
    glanda_hdmi_video dut(.*);

    task pixel(input [31:0] colors,input bit second,input bit active,
               input bit hs,input bit vs,input [15:0] expected);
        begin
            @(negedge clk);
            while(phase != 0) @(negedge clk);
            rgb_pair=colors; odd=second; de=active; hsync=hs; vsync=vs;
            @(posedge hdmi_clk); #1;
            if (hdmi_data!==expected || hdmi_de!==active ||
                hdmi_hsync!==hs || hdmi_vsync!==vs)
                $fatal(1,"HDMI sample %h (expected %h), DE/HS/VS %b%b%b",
                       hdmi_data,expected,hdmi_de,hdmi_hsync,hdmi_vsync);
        end
    endtask
    initial begin
        repeat(4) @(negedge clk); reset=0;
        pixel(32'h001ff800,0,1,1,1,16'ha552); // red then blue, Cb:Y
        pixel(32'h001ff800,1,1,1,1,16'haf29); // red then blue, Cr:Y
        pixel(32'h0000ffff,0,1,1,1,16'h80eb); // white then black
        pixel(32'h0000ffff,1,1,1,1,16'h8010);
        pixel(32'hffffffff,0,0,0,1,16'h8010); // horizontal blanking
        pixel(32'hffffffff,0,0,1,0,16'h8010); // vertical blanking
        $display("PASS: RGB565 to averaged Cb/Cr+Y, blanking and forwarded-clock phase");
        $finish;
    end
    initial begin #100000; $fatal(1,"HDMI test timeout"); end
endmodule
