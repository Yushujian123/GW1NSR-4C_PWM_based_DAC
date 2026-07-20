// ============================================================================
// 文件名: top.v
// 功能描述: 顶层文件，集成 Cortex-M3、波表 RAM、DDS 与 SD-DAC，支持双模式复用
// ============================================================================

module top (
    input  wire clk,            // 外部 27MHz 晶振
    input  wire rst_n,          // 外部低电平复位
    input  wire uart0_rxd,      // UART 接收
    output wire uart0_txd,      // UART 发送
    output wire led_pll_lock,   // PLL 锁定指示灯
    output wire dac_pdm_out     // DAC 1-bit PDM 物理输出
);

    // ========================================================================
    // 1. 内部时钟与复位网络
    // ========================================================================
    wire clk_144m, clk_72m, pll_lock;
    wire sys_rst_n = rst_n & pll_lock; 
    assign led_pll_lock = pll_lock;

    Gowin_PLLVR clock_pll (
        .clkin   (clk),         
        .clkout  (clk_144m),    // 144MHz for FPGA DSP logic
        .clkoutd (clk_72m),     // 72MHz for ARM & APB
        .lock    (pll_lock)
    );

    // ========================================================================
    // 2. Cortex-M3 硬核例化 (引出 APB 总线)
    // ========================================================================
    wire        m_pclk, m_prst, m_psel, m_penable, m_pwrite;
    wire [7:0]  m_paddr;
    wire [31:0] m_pwdata;
    reg  [31:0] m_prdata;

    Gowin_EMPU_Top M3_hardcore (
        .sys_clk         (clk_72m),
        .reset_n         (sys_rst_n),
        .uart0_rxd       (uart0_rxd),
        .uart0_txd       (uart0_txd),
        .master_pclk     (m_pclk),
        .master_prst     (m_prst),
        .master_psel1    (m_psel),
        .master_penable  (m_penable),
        .master_paddr    (m_paddr),
        .master_pwrite   (m_pwrite),
        .master_pwdata   (m_pwdata),
        .master_prdata1  (m_prdata),
        .master_pready1  (1'b1),
        .master_pslverr1 (1'b0),
        .master_pstrb    (),
        .master_pprot    ()
    );

    // ========================================================================
    // 3. APB 读写控制逻辑 (运行在 72MHz)
    // ========================================================================
    reg [7:0]  ctrl_reg;        // 0x00: [0]EN, [1]MODE (0=DAC, 1=DDS), [6]UPDATE
    reg [15:0] dac_dir_val;     // 0x04: DAC 直写数据
    reg [31:0] dds_ftw;         // 0x08: 频率控制字
    reg [31:0] dds_pow;         // 0x0C: 相位控制字
    reg [9:0]  ram_addr;        // 0x10: 波表写入地址指针
    reg        update_req_reg;  // 更新脉冲

    wire apb_write = m_psel && m_penable && m_pwrite;
    wire ram_wea   = apb_write && (m_paddr == 8'h14); // 0x14 触发 RAM 写入

    always @(posedge m_pclk or posedge m_prst) begin
        if (m_prst) begin
            ctrl_reg    <= 8'd0;
            dac_dir_val <= 16'd0;
            dds_ftw     <= 32'd0;
            dds_pow     <= 32'd0;
            ram_addr    <= 10'd0;
            update_req_reg <= 1'b0;
        end else begin
            update_req_reg <= 1'b0; // 默认拉低，形成单脉冲

            if (apb_write) begin
                case (m_paddr)
                    8'h00: begin
                        ctrl_reg <= m_pwdata[7:0];
                        if (m_pwdata[6]) update_req_reg <= 1'b1;
                    end
                    8'h04: dac_dir_val <= m_pwdata[15:0];
                    8'h08: dds_ftw     <= m_pwdata;
                    8'h0C: dds_pow     <= m_pwdata;
                    8'h10: ram_addr    <= m_pwdata[9:0];
                    8'h14: ram_addr    <= ram_addr + 1'b1; // 地址自增
                    default: ;
                endcase
            end
        end
    end

    // APB 读返回 (简单的组合逻辑)
    always @(*) begin
        case (m_paddr)
            8'h00: m_prdata = {24'd0, ctrl_reg};
            8'h04: m_prdata = {16'd0, dac_dir_val};
            8'h08: m_prdata = dds_ftw;
            8'h0C: m_prdata = dds_pow;
            8'h10: m_prdata = {22'd0, ram_addr};
            default: m_prdata = 32'd0;
        endcase
    end

    // ========================================================================
    // 4. 顶层全局 CDC 影子寄存器 (跨时钟域安全，运行在 144MHz)
    // ========================================================================
    reg [7:0]  ctrl_reg_active;
    reg [15:0] dac_dir_active;
    reg req_d1, req_d2, req_d3;

    always @(posedge clk_144m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            req_d1          <= 1'b0;
            req_d2          <= 1'b0;
            req_d3          <= 1'b0;
            ctrl_reg_active <= 8'd0;
            dac_dir_active  <= 16'd0;
        end else begin
            req_d1 <= update_req_reg;
            req_d2 <= req_d1;
            req_d3 <= req_d2;
            
            // 在 144MHz 时钟域捕获更新脉冲上升沿，原子化应用所有顶层控制
            if (req_d2 && !req_d3) begin
                ctrl_reg_active <= ctrl_reg;
                dac_dir_active  <= dac_dir_val;
            end
        end
    end

    // ========================================================================
    // 5. 波表 RAM、DDS 与 DAC 模块连接
    // ========================================================================
    wire [9:0]  dds_wave_addr;
    wire [15:0] ram_wave_data;
    wire [15:0] sd_dac_din;

    // 波表 RAM (双口)
    Gowin_SDPB DAC_Wave_data (
        .clka   (m_pclk),         
        .cea    (ram_wea),        
        .reseta (m_prst),         
        .ada    (ram_addr),       
        .din    (m_pwdata[15:0]), 

        .clkb   (clk_144m),       
        .ceb    (ctrl_reg_active[0]), // 读使能受同步后的全局 EN 控制
        .resetb (~sys_rst_n),     
        .oce    (1'b1),           
        .adb    (dds_wave_addr),  
        .dout   (ram_wave_data)   
    );
    
    // DDS 引擎
    wire dds_enable = ctrl_reg_active[0] & ctrl_reg_active[1]; // EN & MODE
    dds_engine dds1 (
        .clk        (clk_144m),   
        .rst_n      (sys_rst_n),  
        .dds_en     (dds_enable), 
        .dds_clr    (1'b0),       
        .ftw_in     (dds_ftw),    
        .pow_in     (dds_pow),    
        .update_req (update_req_reg), // 传入原始 72M 脉冲，DDS 内部也会同步
        .wave_addr  (dds_wave_addr)   
    );

    // 核心复用器: DDS模式选RAM输出，DAC模式选寄存器直写
    assign sd_dac_din = ctrl_reg_active[1] ? ram_wave_data : dac_dir_active;

    // Sigma-Delta DAC
    sigma_delta_2nd dac1 (
        .clk        (clk_144m),   
        .rst_n      (sys_rst_n),  
        .din        (sd_dac_din), 
        .pdm_out    (dac_pdm_out) 
    );

endmodule