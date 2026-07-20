# 1. 声明这是交叉编译 (脱离 Windows 环境)
set(CMAKE_SYSTEM_NAME Generic)

# 强行跳过 CMake 的编译器完整性测试 (裸机开发必备金牌)
set(CMAKE_C_COMPILER_WORKS TRUE)
set(CMAKE_CXX_COMPILER_WORKS TRUE)

set(CMAKE_SYSTEM_PROCESSOR arm)

# 2. 强制指定 ARM GCC 编译套件 (前提是你的电脑已经装了 arm-none-eabi-gcc 并配置了环境变量)
set(CMAKE_C_COMPILER "arm-none-eabi-gcc")
set(CMAKE_CXX_COMPILER "arm-none-eabi-g++")
set(CMAKE_ASM_COMPILER "arm-none-eabi-gcc")
set(CMAKE_OBJCOPY "arm-none-eabi-objcopy")
set(CMAKE_SIZE "arm-none-eabi-size")

# 3. 为高云 GW1NSR-4C (Cortex-M3) 注入灵魂编译参数
# -mthumb: 指令集模式
# -O2: 开启工业级优化 (方便跑 TDR 算法)
# -ffunction-sections -fdata-sections: 垃圾代码回收机制 (极大地缩小最终固件体积)
set(COMMON_FLAGS "-mcpu=cortex-m3 -mthumb -mfloat-abi=soft -O2 -ffunction-sections -fdata-sections")

# 把参数塞给编译器
set(CMAKE_C_FLAGS "${COMMON_FLAGS}" CACHE INTERNAL "C Compiler options")
set(CMAKE_CXX_FLAGS "${COMMON_FLAGS}" CACHE INTERNAL "C++ Compiler options")
set(CMAKE_ASM_FLAGS "${COMMON_FLAGS} -x assembler-with-cpp" CACHE INTERNAL "ASM Compiler options")