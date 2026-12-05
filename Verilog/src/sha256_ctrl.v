`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 08/17/2026 10:12:33 PM
// Design Name: 
// Module Name: sha256_ctrl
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


module sha256_ctrl (
    input  wire        clk,            // System clock
    input  wire        rstn,           // Active-low asynchronous reset

    input  wire        start,
    input  wire        next_block,    
    input  wire        is_last_block, 
    output reg         ready,         
    output reg         digest_valid,   

    output reg         load_word,         

    output reg         init_comp,      
    output reg         enable_comp,    
    input  wire        comp_done,      


    output reg  [5:0]  round_cnt
);
    localparam IDLE = 3'b000, INIT_BLK = 3'b001, LOAD_WORD = 3'b010, C_LOOP = 3'b011, CHECK_BLK = 3'b100, DONE = 3'b101;
    
    reg [2:0] current_state; 
    reg [2:0] next_state;
    
    always @(posedge clk or negedge rstn) begin
        if(!rstn) begin
            current_state <= IDLE;
            ready         <= 1'b1;
            digest_valid  <= 1'b0;
            load_word     <= 1'b0;
            init_comp     <= 1'b0;
            enable_comp   <= 1'b0;
            round_cnt     <= 6'd0;
        end
        else begin
            current_state <= next_state;
            case (next_state)
                IDLE: begin
                    ready        <= 1'b1;
                    digest_valid <= 1'b0;
                    load_word    <= 1'b0;
                    init_comp    <= 1'b0;
                    enable_comp  <= 1'b0;
                    round_cnt    <= 6'd0;
                end
    
                INIT_BLK: begin
                    ready     <= 1'b0;
                    init_comp <= 1'b1;
                end
    
                LOAD_WORD: begin
                    ready     <= 1'b0;
                    load_word <= 1'b1;
                    init_comp <= 1'b0;
                    round_cnt <= 6'd0;
                end
    
                C_LOOP: begin
                    enable_comp <= 1'b1;
                    load_word   <= 1'b0;
                    if (current_state == C_LOOP)
                        round_cnt <= round_cnt + 6'd1;
                    else
                        round_cnt <= 6'd0;
                end
    
                CHECK_BLK: begin
                    enable_comp <= 1'b0;
                    ready       <= 1'b1;
                end
    
                DONE: begin
                    digest_valid <= 1'b1;
                end
            endcase
        end
    end
    
    
    // Next_state logic.
    always @(*) begin
        // Defining Default state when the next_state is not driven by the case block.
        next_state = current_state;
        
        // Case Block to compute the next_state.
        case (current_state)
            IDLE: begin
                if(start) begin
                    next_state = INIT_BLK;
                end
            end

            INIT_BLK: begin
                next_state = LOAD_WORD;
            end

            LOAD_WORD: begin
                next_state = C_LOOP;
            end

            C_LOOP: begin
                if(round_cnt == 6'd63) begin
                    next_state = CHECK_BLK;
                end
            end

            CHECK_BLK: begin
                if (next_block)
                    next_state = LOAD_WORD;
                else if (is_last_block)
                    next_state = DONE;
                else
                    next_state = CHECK_BLK;
            end
            
            DONE: begin
                next_state = IDLE;
            end
            default: next_state = IDLE;
        endcase
    end
endmodule
