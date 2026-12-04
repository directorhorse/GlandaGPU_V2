// AXI4-Lite slave with independent write-address and write-data latches.
module glanda_mmio (
    input  wire        clk, reset,
    input  wire [11:0] awaddr, araddr,
    input  wire        awvalid, wvalid, bready, arvalid, rready,
    output wire        awready, wready, arready,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg  [1:0]  bresp, rresp,
    output reg         bvalid, rvalid,
    output reg  [31:0] rdata,

    output reg  [31:0] render_base,
    output wire [3:0]  command,
    output wire [9:0]  x, y, w, h,
    output wire [11:0] color,
    output reg         start,
    input  wire        busy, render_fault,

    output reg         scan_enable,
    output reg  [31:0] scan_base,
    input  wire [31:0] active_base,
    input  wire        active_enable, in_vblank, vblank_irq, underflow, scan_fault,
    input  wire        hdmi_configured, hdmi_nack,
    output wire        irq
);
    reg have_address, have_data;
    reg [11:0] write_address;
    reg [31:0] write_data;
    reg [3:0] write_strobe;
    reg [3:0] saved_command;
    reg [31:0] coord0, coord1;
    reg [11:0] saved_color;
    reg [4:0] irq_pending, irq_enable;
    reg busy_previous;
    reg [31:0] frame_sequence;
    wire [4:0] events = {underflow, scan_fault, render_fault, vblank_irq, busy_previous && !busy};
    wire commit = have_address && have_data && !bvalid;
    wire [31:0] masked_data = merge(0, write_data, write_strobe);
    wire [31:0] next_scan_base = merge(scan_base, write_data, write_strobe);
    wire clear_irq = commit && write_address == 12'h014;
    assign command = saved_command;
    assign {y,x} = {coord0[25:16], coord0[9:0]};
    assign {h,w} = {coord1[25:16], coord1[9:0]};
    assign color = saved_color;
    assign awready = !have_address && !bvalid;
    assign wready = !have_data && !bvalid;
    assign arready = !rvalid;
    assign irq = |(irq_pending & irq_enable);

    function [31:0] merge;
        input [31:0] old_data, new_data;
        input [3:0] strobes;
        integer byte_index;
        begin
            for (byte_index=0; byte_index<4; byte_index=byte_index+1)
                merge[byte_index*8+:8] = strobes[byte_index] ?
                    new_data[byte_index*8+:8] : old_data[byte_index*8+:8];
        end
    endfunction

    function valid_frame;
        input [31:0] addr;
        begin
            // ZedBoard PS DDR extends through 0x1fffffff.
            valid_frame = addr[5:0] == 0 && addr >= 32'h00100000 && addr <= 32'h1ff6a000;
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            have_address <= 0;
            have_data <= 0;
            write_address <= 0;
            write_data <= 0;
            write_strobe <= 0;
            bresp <= 0;
            rresp <= 0;
            bvalid <= 0;
            rvalid <= 0;
            rdata <= 0;
            render_base <= 0;
            saved_command <= 0;
            coord0 <= 0;
            coord1 <= 0;
            saved_color <= 0;
            start <= 0;
            scan_enable <= 0;
            scan_base <= 0;
            irq_pending <= 0;
            irq_enable <= 0;
            busy_previous <= 0;
            frame_sequence <= 0;
        end else begin
            start <= 0;
            busy_previous <= busy;
            irq_pending <= (irq_pending & ~(clear_irq ? masked_data[4:0] : 5'b0)) | events;
            if (vblank_irq) frame_sequence <= frame_sequence + 1'b1;

            if (awvalid && awready) begin
                write_address <= awaddr;
                have_address <= 1;
            end
            if (wvalid && wready) begin
                write_data <= wdata;
                write_strobe <= wstrb;
                have_data <= 1;
            end
            if (bvalid && bready) bvalid <= 0;
            if (commit) begin
                have_address <= 0;
                have_data <= 0;
                bvalid <= 1;
                bresp <= 0;
                if (write_strobe != 0) begin
                    case (write_address)
                        12'h004: if (write_strobe[0]) begin
                            if (busy || (write_data[4] &&
                                (!valid_frame(render_base) || write_data[3:0] == 0 || write_data[3:0] > 3)))
                                bresp <= 2'b10;
                            else begin
                                saved_command <= write_data[3:0];
                                start <= write_data[4];
                            end
                        end
                        12'h008: if (!busy) coord0 <= merge(coord0, write_data, write_strobe);
                                 else bresp <= 2'b10;
                        12'h00c: if (!busy) coord1 <= merge(coord1, write_data, write_strobe);
                                 else bresp <= 2'b10;
                        12'h010: if (!busy) begin
                            if (write_strobe[0]) saved_color[7:0] <= write_data[7:0];
                            if (write_strobe[1]) saved_color[11:8] <= write_data[11:8];
                        end else bresp <= 2'b10;
                        12'h014: ; // W1C, with simultaneous events taking precedence.
                        12'h018: if (write_strobe[0]) irq_enable <= write_data[4:0];
                        12'h01c: if (!busy) render_base <= merge(render_base, write_data, write_strobe);
                                 else bresp <= 2'b10;
                        12'h100: if (write_strobe[0]) begin
                            if (write_data[0] && !valid_frame(scan_base)) bresp <= 2'b10;
                            else scan_enable <= write_data[0];
                        end
                        12'h104: if (scan_enable && !valid_frame(next_scan_base)) bresp <= 2'b10;
                                 else scan_base <= next_scan_base;
                        default: bresp <= 2'b10;
                    endcase
                end
            end

            if (rvalid && rready) rvalid <= 0;
            if (arvalid && arready) begin
                rvalid <= 1;
                rresp <= 0;
                case (araddr)
                    12'h000: rdata <= {30'b0, in_vblank, busy};
                    12'h004: rdata <= {28'b0, saved_command};
                    12'h008: rdata <= coord0;
                    12'h00c: rdata <= coord1;
                    12'h010: rdata <= {20'b0, saved_color};
                    12'h014: rdata <= {27'b0, irq_pending};
                    12'h018: rdata <= {27'b0, irq_enable};
                    12'h01c: rdata <= render_base;
                    12'h020: rdata <= 32'h474c0002;
                    12'h100: rdata <= {31'b0, scan_enable};
                    12'h104: rdata <= scan_base;
                    12'h108: rdata <= active_base;
                    12'h10c: rdata <= {30'b0, in_vblank, active_enable};
                    12'h110: rdata <= frame_sequence;
                    12'h114: rdata <= {30'b0, hdmi_nack, hdmi_configured};
                    default: begin
                        rdata <= 0;
                        rresp <= 2'b10;
                    end
                endcase
            end
        end
    end
endmodule
