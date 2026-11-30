#ifndef I2S_H
#define I2S_H

#include <xil_types.h>
#ifdef __cplusplus
extern "C" {
#endif

/* Include files */
#include "xi2srx.h"
#include "xi2stx.h"
#include "xil_printf.h"

/* Function declarations */
int init_i2s_rx(UINTPTR RX_BaseAddress);

int init_i2s_tx(UINTPTR TX_BaseAddress);

int init_audio_config(UINTPTR RX_BaseAddress, UINTPTR TX_BaseAddress);

#ifdef __cplusplus
}
#endif
#endif