// ============================================================================
// 文件名: top.v
// 功能描述: GW1NSR-4C 系统顶层文件，集成 Cortex-M3、波表 RAM、DDS 与 SD-DAC 
// 核心优化: 顶层全控制位原子化 CDC 同步，附加双重级联时序切割流水线
// ============================================================================

module top (
    input  wire clk,            // 外部 27MHz 晶振
    input  wire rst_n,          // 外部低电平复位
    
    input  wire uart0_rxd,      // UART 接收 (用于上位机调试)
    output wire uart0_txd,      // UART 发送 (用于上位机调试)
    
    output wire led_pll_lock,   // PLL 锁定指示灯
    output wire dac_pdm_out     // DAC 1-bit PDM 物理输出 (需外接 RC 低通滤波)
);

    // ========================================================================
    // 1. 内部时钟与全局可靠复位网络
    // ========================================================================
    wire clk_144m;      // DSP与射频核心时钟 (DDS, SD-DAC, RAM读端口)
    wire clk_72m;       // 总线与内核时钟 (Cortex-M3, APB 桥)
    wire pll_lock;
    
    wire sys_rst_n = rst_n & pll_lock; 
    assign led_pll_lock = pll_lock;

    Gowin_PLLVR clock_pll (
        .clkin   (clk),         
        .clkout  (clk_144m),    // Target: 144MHz
        .clkoutd (clk_72m),     // Target: 72MHz
        .lock    (pll_lock)
    );

    // ========================================================================
    // 2. Cortex-M3 硬核处理器例化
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
    // 3. APB 读写状态机控制逻辑 (72MHz 时钟域)
    // ========================================================================
    reg [7:0]  ctrl_reg;        // 0x00: [0]EN, [1]MODE (0:DAC, 1:DDS), [6]UPDATE触发
    reg [15:0] dac_dir_val;     // 0x04: DAC 直写模拟数据
    reg [31:0] dds_ftw;         // 0x08: DDS 频率控制字
    reg [31:0] dds_pow;         // 0x0C: DDS 相位偏移字
    reg [9:0]  ram_addr;        // 0x10: 波表写地址指针
    reg        update_req_reg;  // 跨时钟域更新脉冲发起端

    wire apb_write = m_psel && m_penable && m_pwrite;
    wire ram_wea   = apb_write && (m_paddr == 8'h14); // 往 0x14 写数据自动产生 RAM 写使能

    always @(posedge m_pclk or posedge m_prst) begin
        if (m_prst) begin
            ctrl_reg       <= 8'd0;
            dac_dir_val    <= 16'd0;
            dds_ftw        <= 32'd0;
            dds_pow        <= 32'd0;
            ram_addr       <= 10'd0;
            update_req_reg <= 1'b0;
        end else begin
            update_req_reg <= 1'b0; // 默认拉低，实现触发位单脉冲

            if (apb_write) begin
                case (m_paddr)
                    8'h00: begin
                        ctrl_reg <= m_pwdata[7:0];
                        if (m_pwdata[6]) update_req_reg <= 1'b1; // 检测到 UPDATE 命令
                    end
                    8'h04: dac_dir_val <= m_pwdata[15:0];
                    8'h08: dds_ftw     <= m_pwdata;
                    8'h0C: dds_pow     <= m_pwdata;
                    8'h10: ram_addr    <= m_pwdata[9:0];
                    8'h14: ram_addr    <= ram_addr + 1'b1; // 写入波形点后，地址自动自增
                    default: ;
                endcase
            end
        end
    end

    // 安全合规的 APB 读回逻辑 (带有 penable 打拍)
    always @(posedge m_pclk or posedge m_prst) begin
        if (m_prst) begin
            m_prdata <= 32'd0;
        end else if (m_psel && !m_penable && !m_pwrite) begin
            case (m_paddr)
                8'h00: m_prdata <= {24'd0, ctrl_reg};
                8'h04: m_prdata <= {16'd0, dac_dir_val};
                8'h08: m_prdata <= dds_ftw;
                8'h0C: m_prdata <= dds_pow;
                8'h10: m_prdata <= {22'd0, ram_addr};
                default: m_prdata <= 32'd0;
            endcase
        end
    end

    // ========================================================================
    // 4. 顶层全局 CDC 影子寄存器 (144MHz 时钟域，防御数据撕裂)
    // ========================================================================
    reg [7:0]  ctrl_reg_active;
    reg [15:0] dac_dir_active;
    
    // 脉冲打拍器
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
            
            // 提取上升沿：在这个无隐患的绝对安全时刻，原子化加载所有配置参数
            if (req_d2 && !req_d3) begin
                ctrl_reg_active <= ctrl_reg;
                dac_dir_active  <= dac_dir_val;
            end
        end
    end

    // ========================================================================
    // 5. 核心计算与存储 IP 核例化
    // ========================================================================
    wire [9:0]  dds_wave_addr;
    wire [15:0] ram_wave_data;

    // --- 高云双口块 RAM (BSRAM) ---
    Gowin_SDPB DAC_Wave_data (
        // Port A: 72MHz 供 CPU 极速写入
        .clka   (m_pclk),         
        .cea    (ram_wea),        
        .reseta (m_prst),         
        .ada    (ram_addr),       
        .din    (m_pwdata[15:0]), 

        // Port B: 144MHz 供硬件逻辑死循环读取
        .clkb   (clk_144m),       
        .ceb    (ctrl_reg_active[0]), // 读使能受同步后的全局 EN 控制
        .resetb (~sys_rst_n),     
        .oce    (1'b1),           
        .adb    (dds_wave_addr),  
        .dout   (ram_wave_data)   
    );
    
    // --- 独立 DDS 相位累加引擎 ---
    wire dds_enable = ctrl_reg_active[0] & ctrl_reg_active[1]; // EN=1 且 MODE=1 才运行
    dds_engine dds1 (
        .clk        (clk_144m),   
        .rst_n      (sys_rst_n),  
        .dds_en     (dds_enable), 
        .dds_clr    (1'b0),       
        .ftw_in     (dds_ftw),    
        .pow_in     (dds_pow),    
        .update_req (update_req_reg), // 传入脉冲，DDS 内部也会原子化更新 FTW
        .wave_addr  (dds_wave_addr)   
    );

    // ========================================================================
    // 6. 核心时序拯救者：双重级联流水线寄存器
    // ========================================================================
    reg [15:0] ram_wave_data_sync; 
    reg [15:0] sd_dac_din_sync;    
    
    always @(posedge clk_144m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            ram_wave_data_sync <= 16'd0;
            sd_dac_din_sync    <= 16'd0;
        end else begin
            // 【流水线 1级】直接接住 RAM 吐出来的数据，彻底掩盖 BSRAM 巨大的物理延迟
            ram_wave_data_sync <= ram_wave_data;
            
            // 【流水线 2级】让数据穿过 MUX 并打拍暂存，使 DAC 在下一拍能从满血状态开始运算
            sd_dac_din_sync <= ctrl_reg_active[1] ? ram_wave_data_sync : dac_dir_active;
        end
    end

    // ========================================================================
    // 7. Sigma-Delta PDM 输出引脚
    // ========================================================================
    sigma_delta_2nd dac1 (
        .clk        (clk_144m),   
        .rst_n      (sys_rst_n),  
        .din        (sd_dac_din_sync), // 传入双重隔离后的纯净信号
        .pdm_out    (dac_pdm_out) 
    );

endmodule