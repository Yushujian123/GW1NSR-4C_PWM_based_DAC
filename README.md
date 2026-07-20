# GW1NSR-4C_Sigmadelta_based_DAC

# 一、项目概述

​	本项目是基于GW1NSR-4C的TDR时域反射计的前置项目，主要是作为验证ARM和FPGA通过APB总线通信的样例，该工程包含的主要内容如下：

ARM:

1. 通过APB总线对自定义外设进行控制，单个值输入调节DAC输出
2. 使用BSRAM建立波表，可以整个波表循环输出

FPGA:

1. 建立APB slave的Sigmadelta DAC控制器
2. PLLVR 得到144M 和 72M时钟
3. 为Sigmadelta DAC添加循环控制器

实现顺序：

1. 搭建ARM开发环境，能够编译生成bin文件，并且可以通过debug插件进行调试
1. 搭建FPGA开发环境，可以通过QueateSim进行仿真
1. 编写验证Sigmadeta DAC
1. 编写APB_Slave和DPRAM的接口
1. 搭建完整上层，建立并且完整约束时钟
1. 编写ARM端的控制程序