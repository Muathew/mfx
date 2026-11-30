#ifndef I2C_H
#define I2C_H
#include "xiic.h"
#include "xparameters.h"
#include <sleep.h>
//#include "xil_printf.h"
//#include "xil_types.h"
//#include "xstatus.h"

#define AIC3104_ADDR 0x18
#define I2C_SCLK_RATE 100000

int init_i2c(u8 i2c_device_address);

int AIC3104_WriteReg(u32 BaseAddress, u8 i2c_device_address, u8 reg, u8 data);

int audio_codec_init(void);
#endif