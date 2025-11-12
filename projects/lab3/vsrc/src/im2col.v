`timescale 1ns / 1ps

module im2col #(
    parameter IMG_C       = 1,
    parameter IMG_W       = 8,
    parameter IMG_H       = 8,
    parameter DATA_WIDTH  = 8,
    parameter ADDR_WIDTH  = 32,
    parameter FILTER_SIZE = 3,
    parameter IMG_BASE    = 16'h0000,
    parameter IM2COL_BASE = 16'h2000
) (
    input clk,
    input rst_n,
    input [DATA_WIDTH-1:0] data_rd,
    output [DATA_WIDTH-1:0] data_wr,
    output [ADDR_WIDTH-1:0] addr_wr,
    output [ADDR_WIDTH-1:0] addr_rd,
    output reg done,
    output reg mem_wr_en
);
  // FSM state definitions
  localparam S_IDLE = 2'd0;  // 空闲状态，等待复位结束
  localparam S_CALC = 2'd1;  // 计算地址和标志位
  localparam S_WRITE = 2'd2;  // 执行写操作并更新计数器

  // Kernel compute parameters
  localparam PADDING_SIZE = (FILTER_SIZE-1)/2 ; // Accroding the requirment, could get the value easierly.
  localparam STRIDE = 1;
  localparam OUT_ROWS = IMG_H * IMG_W;  //输出矩阵的行数
  localparam OUT_COLS = FILTER_SIZE * FILTER_SIZE * IMG_C;  ////输出矩阵的列数
  localparam OUT_W = IMG_W;  //输出特征图的宽度
  localparam OUT_H = IMG_H;  //输出特征图的高度

  reg [1:0] cur_state, next_state;

  // 循环计数器(不过用的是if)
  reg [($clog2(IMG_W) > 0       ? $clog2(IMG_W)       : 1) -1:0] out_x;
  reg [($clog2(IMG_H) > 0       ? $clog2(IMG_H)       : 1) -1:0] out_y;
  reg [($clog2(FILTER_SIZE) > 0 ? $clog2(FILTER_SIZE) : 1) -1:0] kernel_x;
  reg [($clog2(FILTER_SIZE) > 0 ? $clog2(FILTER_SIZE) : 1) -1:0] kernel_y;
  reg [($clog2(IMG_C) > 0       ? $clog2(IMG_C)       : 1) -1:0] in_c;

  // 用于地址计算的中间值
  reg [($clog2(IMG_W) > 0    ? $clog2(IMG_W)    : 1) -1:0] in_x;
  reg [($clog2(IMG_H) > 0    ? $clog2(IMG_H)    : 1) -1:0] in_y;
  reg [($clog2(OUT_ROWS) > 0 ? $clog2(OUT_ROWS) : 1) -1:0] cur_row;
  reg [($clog2(OUT_COLS) > 0 ? $clog2(OUT_COLS) : 1) -1:0] cur_col;


  reg padding_flag;  // 等于1时,表示像内存中写入0, 即填充的数据.

  assign addr_rd = IMG_BASE + IMG_C * in_x + IMG_C * IMG_W * in_y + in_c;
  assign addr_wr = IM2COL_BASE + OUT_ROWS * cur_col + cur_row;
  assign data_wr = padding_flag ? {DATA_WIDTH{1'b0}} : data_rd;

  always @(posedge clk) begin
    if (!rst_n) begin
      done <= 0;
      mem_wr_en <= 0;
      out_x <= 0;
      out_y <= 0;
      cur_row <= 0;
      cur_col <= 0;
      kernel_x <= 0;
      kernel_y <= 0;
      in_x <= 0;
      in_y <= 0;
      in_c <= 0;
      padding_flag <= 0;
    end else begin
      if (out_y < OUT_H) begin
        if (out_x < OUT_W) begin
          cur_row <= out_y * OUT_W + out_x;
          if (in_c < IMG_C) begin
            if (kernel_y < FILTER_SIZE) begin
              if (kernel_x < FILTER_SIZE) begin
                // 计算读写内存所需的地址和数据
                if ((out_y*STRIDE + kernel_y < PADDING_SIZE) || (out_x*STRIDE + kernel_x < PADDING_SIZE) ||
                    (out_y*STRIDE + kernel_y >= PADDING_SIZE + IMG_H) || (out_x*STRIDE + kernel_x >= PADDING_SIZE + IMG_H)) begin
                  // 表示在边界区域, 需写的数据为0
                  in_x <= in_x;
                  in_y <= in_y;
                  padding_flag <= 1;
                end else begin
                  // 表示不再边界区域.
                  in_x <= out_x * STRIDE + kernel_x - PADDING_SIZE;
                  in_y <= out_y * STRIDE + kernel_y - PADDING_SIZE;
                  padding_flag <= 0;
                end
                cur_col <= in_c * (FILTER_SIZE*FILTER_SIZE) + kernel_y * FILTER_SIZE + kernel_x; //有了这个和cur_row,就可以算出addr_wr
                if (cur_state == S_CALC) begin
                  mem_wr_en <= 1;
                  kernel_x  <= kernel_x;
                end else if (cur_state == S_WRITE) begin
                  mem_wr_en <= 0;
                  kernel_x  <= kernel_x + 1;
                end
              end else begin
                kernel_x <= 0;
                kernel_y <= kernel_y + 1;
              end
            end else begin
              kernel_y <= 0;
              in_c <= in_c + 1;
            end
          end else begin
            in_c  <= 0;
            out_x <= out_x + 1;
          end
        end else begin
          out_x <= 0;
          out_y <= out_y + 1;
        end
      end else begin
        done <= 1;
      end
    end
  end

  // 状态机
  always @(posedge clk) begin
    if (!rst_n) begin
      cur_state  <= S_IDLE;
      next_state <= S_IDLE;
    end else begin
      cur_state <= next_state;
    end
  end

  always @(posedge clk) begin
    case (cur_state)
      S_IDLE: begin
        if (done) begin
          next_state <= S_IDLE;
        end else begin
          next_state <= S_CALC;
        end
      end
      S_CALC: begin
        // 计算周期, 无条件进入下一状态
        // 读写内存只需一周期,数据将在进入write状态前准备号
        next_state <= S_WRITE;
      end
      S_WRITE: begin
        if (mem_wr_en == 1) begin
          //到这里的时候,已经写完数据了
          next_state <= S_IDLE;
        end
      end
      default: begin
      end

    endcase
  end

endmodule

