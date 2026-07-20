/*
 ******************************************************************************************
 * @file        main.c
 * @author      GowinSemiconductor
 * @device      Gowin_EMPU(GW1NS-4C)
 * @brief       Main program body.
 ******************************************************************************************
 */

/* Includes ------------------------------------------------------------------*/
#include "gw1ns4c.h"
#include "tdr_main.h"
#include "tdr_cmd.h"
#include "tdr_store.h"
#include "tdr_fpga_if.h"
#include "delay.h"
#include "uart.h"

/** @addtogroup GW1NS4C_StdPeriph_Template
  * @{
  */

/**
  * @brief  Main program.
  * @param  None
  * @retval None
  */
int main(void)
{
  /* SystemInit() is called from startup file before main */

  /* ---- 1. 基础初始化 ---- */
  delay_init();                       /* SysTick 延时初始化 */

  /* ---- 2. UART 初始化（115200bps, 8N1, TX+RX 使能） ---- */
  uart_init(UART0, 115200, 1, 1, 0, 0, 0, 0);
  printf("\r\n========================================\r\n");
  printf("  TDR Firmware V1.0 — GW1NSR-4C\r\n");
  printf("  Panguan-Z 时域反射计\r\n");
  printf("========================================\r\n\r\n");

  /* ---- 3. FPGA 接口初始化（等待 PLL 锁定） ---- */
  printf("Initializing FPGA interface...\r\n");
  tdr_fpga_init();

  /* ---- 4. 使能 FPGA 中断 ---- */
  tdr_fpga_int_enable(TDR_INT_SCAN_DONE | TDR_INT_TDC_VALID);
  NVIC_EnableIRQ(USER_INT0_IRQn);

  /* ---- 5. 数据存储初始化 ---- */
  tdr_store_init();

  /* ---- 6. TDR 主控初始化（加载配置、设置默认参数） ---- */
  tdr_main_init();

  /* ---- 7. 命令处理器初始化 ---- */
  tdr_cmd_init();

  printf("System ready. Type HELP.\r\n");
  printf("> ");

  /* ---- 8. 主循环 ---- */
  while (1) {
    tdr_main_run();   /* TDR 状态机驱动 */
    tdr_cmd_poll();   /* UART 命令处理 */
  }
}

#ifdef  USE_FULL_ASSERT
/**
  * @brief  Reports the name of the source file and the source line number
  *         where the assert_param error has occurred.
  * @param  file: pointer to the source file name
  * @param  line: assert_param error line source number
  * @retval None
  */
void assert_failed(uint8_t* file, uint32_t line)
{ 
  /* User can add his own implementation to report the file name and line number,
     ex: printf("Wrong parameters value: file %s on line %d\r\n", file, line) */

  /* Infinite loop */
  while (1)
  {
  }
}
#endif

/**
  * @}
  */
/*************************GowinSemiconductor*****END OF FILE*********************/
