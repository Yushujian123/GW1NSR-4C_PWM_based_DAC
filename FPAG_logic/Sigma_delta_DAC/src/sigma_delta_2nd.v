// ============================================================================
// 文件名: sigma_delta_2nd.v
// 功能描述: 16-bit 二阶 Sigma-Delta (PDM) 模拟输出调制器
// 运行频率: 144MHz (搭配 470kHz 模拟带宽，等效精度 ~15.7 bits)
// ============================================================================

module sigma_delta_2nd (
    input  wire        clk,      // 高频采样时钟 (144MHz)
    input  wire        rst_n,    // 异步复位 (低电平有效)
    input  wire [15:0] din,      // 16位 无符号波形输入 (0 对应 0V, 65535 对应 3.3V)
    output reg         pdm_out   // 1-bit PDM 模拟输出
);

    // 1. 格式转换：无符号 16-bit 转换为有符号 20-bit (消除 signed-to-unsigned 警告)
    wire signed [19:0] s_din = $signed({4'b0000, din}) - 20'sd32768;

    // 2. 生成反馈信号：根据 pdm_out 决定正负满量程
    wire signed [19:0] s_feedback = pdm_out ? 20'sd32768 : -20'sd32768;

    // 3. 定义双重有符号积分器
    reg signed [19:0] sigma1;
    reg signed [19:0] sigma2;

    // 4. 核心反馈环路 (Boser-Wooley Topology)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sigma1  <= 20'sd0;
            sigma2  <= 20'sd0;
            pdm_out <= 1'b0;
        end else begin
            // 积分器 1
            sigma1 <= sigma1 + s_din - s_feedback;
            // 积分器 2
            sigma2 <= sigma2 + sigma1 - s_feedback;
            // 量化器 (超前预测，消除 1 周期延迟震荡)
            pdm_out <= ((sigma2 + sigma1 - s_feedback) >= 20'sd0);
        end
    end

endmodule