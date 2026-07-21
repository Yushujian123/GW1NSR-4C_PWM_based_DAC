// ============================================================================
// 文件名: dds_engine.v
// 功能描述: 独立 DDS 相位累加引擎 (带跨时钟域影子寄存器与安全更新机制)
// ============================================================================

module dds_engine (
    input  wire        clk,        // DDS 高频工作时钟 (144MHz)
    input  wire        rst_n,      // 异步复位 (低电平有效)

    // 运行控制接口
    input  wire        dds_en,     // 模块运行使能
    input  wire        dds_clr,    // 相位强行清零

    // 外部配置输入 (来自 72MHz 慢速时钟域)
    input  wire [31:0] ftw_in,     // 准备写入的 FTW
    input  wire [31:0] pow_in,     // 准备写入的 POW
    input  wire        update_req, // 更新请求脉冲

    // 输出接口
    output wire [9:0]  wave_addr   // 输出 10-bit 寻址地址
);

    // ========================================================================
    // 1. 影子寄存器与打拍同步逻辑 (CDC 安全隔离)
    // ========================================================================
    reg [31:0] ftw_active;
    reg [31:0] pow_active;
    
    reg req_d1, req_d2, req_d3;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_d1     <= 1'b0;
            req_d2     <= 1'b0;
            req_d3     <= 1'b0;
            ftw_active <= 32'd0;
            pow_active <= 32'd0;
        end else begin
            req_d1 <= update_req;
            req_d2 <= req_d1;
            req_d3 <= req_d2;
            
            // 提取上升沿：瞬间将外部数据拉入活动寄存器，避免数据撕裂
            if (req_d2 && !req_d3) begin
                ftw_active <= ftw_in;
                pow_active <= pow_in;
            end
        end
    end

    // ========================================================================
    // 2. 核心相位累加器
    // ========================================================================
    reg [31:0] phase_acc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase_acc <= 32'd0;
        end else if (dds_clr) begin
            phase_acc <= 32'd0;
        end else if (dds_en) begin
            phase_acc <= phase_acc + ftw_active; 
        end
    end

    // ========================================================================
    // 3. 相位叠加与地址截取
    // ========================================================================
    wire [31:0] current_phase = phase_acc + pow_active;
    assign wave_addr = current_phase[31:22];

endmodule