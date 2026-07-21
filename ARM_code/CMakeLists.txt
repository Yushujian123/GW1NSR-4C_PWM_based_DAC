# 指定 CMake 最低版本
cmake_minimum_required(VERSION 3.15)


set(CMAKE_C_COMPILER_WORKS TRUE)
set(CMAKE_CXX_COMPILER_WORKS TRUE)
set(CMAKE_ASM_COMPILER_WORKS TRUE)


include("arm-gcc-toolchain.cmake")
# 定义你的工程名字 (随意改，这里叫 Segma-delat DAC)
project(Segma_delat_DAC C CXX ASM)

# 1. 告诉 CMake 你的头文件 (.h) 都在哪里
# (后面写 C 代码时，#include 就不需要写一长串路径了)
include_directories(
    "library/libraries/cmsis/cm3/core_support/gmd"
    "library/libraries/cmsis/cm3/device_support"
    "library/libraries/drivers/inc"
    # 中间件头文件路径（不包含 3rd_party 子目录）
    "library/middlewares/delay"
    "library/middlewares/uart"
    "library/template"

    # TDR 应用层头文件路径
    "app"
)

# 2. 暴力抓取所有的源码文件 (.c 和 .s)
# 只要在这个目录下的代码，全部拉进编译列表
file(GLOB_RECURSE SOURCES 
    # 包含 library 目录下的所有 C/C++/汇编 源文件
    "library/libraries/cmsis/cm3/core_support/gmd/*.c"
    "library/libraries/cmsis/cm3/device_support/startup/gmd/*.S"
    "library/libraries/cmsis/cm3/device_support/*.c"
    "library/libraries/drivers/src/*.c"
    "library/template/*.c"
)

# 收集 library/middlewares 下的 .c 源文件，但排除 3rd_party 子目录
file(GLOB_RECURSE MIDDLEWARE_SOURCES
    "library/middlewares/*.c"
    "library/middlewares/**/*.c"
)
list(FILTER MIDDLEWARE_SOURCES EXCLUDE REGEX ".*/3rd_party/.*")
list(APPEND SOURCES ${MIDDLEWARE_SOURCES})

# 收集 TDR 应用层源文件
file(GLOB APP_SOURCES "app/*.c")
list(APPEND SOURCES ${APP_SOURCES})

# 3. 指定高云的链接脚本 (极其重要！它告诉编译器代码怎么放在芯片的 Flash 里)
# 注意：路径请根据你实际存放 ld 文件的位置修改
set(LINKER_SCRIPT "${CMAKE_SOURCE_DIR}/library/libraries/cmsis/cm3/device_support/startup/gmd/linker/gw1ns4c_flash.ld")
set(CMAKE_EXE_LINKER_FLAGS "-T ${LINKER_SCRIPT} -Wl,-Map=${PROJECT_NAME}.map -Wl,--gc-sections --specs=nano.specs")

# 4. 组装可执行文件 (.elf)
add_executable(${PROJECT_NAME}.elf ${SOURCES})

# 5. 附加工序：把 .elf 转换成单片机需要的 .bin 文件，顺便打印占用的内存大小
add_custom_command(TARGET ${PROJECT_NAME}.elf POST_BUILD
    COMMAND ${CMAKE_OBJCOPY} -O binary ${PROJECT_NAME}.elf ${PROJECT_NAME}.bin
    COMMAND ${CMAKE_SIZE} ${PROJECT_NAME}.elf
    COMMENT "producing .bin file and printing size"
)