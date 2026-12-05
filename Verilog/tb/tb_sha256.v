`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 08/17/2026 10:12:33 PM
// Design Name: 
// Module Name: tb_sha256
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module tb_sha256;
    reg clk=0, rstn=0, start=0, next_block=0, is_last_block=1;
    reg [511:0] message;
    wire ready, digest_ready;
    wire [255:0] hash;

    sha256_top dut(.clk(clk),.rstn(rstn),.start(start),.next_block(next_block),
        .is_last_block(is_last_block),.ready(ready),.digest_ready(digest_ready),
        .message(message),.hash(hash));

    always #5 clk = ~clk;

    initial begin
        // "abc" padded: 0x616263 80 ... length = 24 bits (0x18)
        message = {32'h61626380, {14{32'h0}}, 32'h00000018};
        #22 rstn = 1;
        @(posedge clk); #1 start = 1;
        @(posedge clk); #1 start = 0;
        wait(digest_ready);
        $display("HASH = %h", hash);
        $display("%s", (hash == 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
