import math

print("const uint16_t sine_wave_1024[1024] = {")
for i in range(1024):
    # 计算 -1 到 +1，映射为 0 到 65535
    val = int((math.sin(2 * math.pi * i / 1024) + 1.0) * 32767.5)
    # 限制极值，防溢出
    if val > 65535: val = 65535
    
    # 打印格式化，每行 10 个数字
    print(f"{val},", end=" ")
    if (i + 1) % 10 == 0:
        print()
print("\n};")