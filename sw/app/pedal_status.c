#include "pedal_status.h"
#include "pedal_params.h"
#include "xgpio.h"
#include "xparameters.h"
#include "xstatus.h"
#include <xil_printf.h>

/* 16-bit input GPIO added by scripts/add_pedal_chain.tcl:
 * [7:0] slide switches, [8] noise gate on (BTN0), [10:9] gate threshold select (BTN1) */
#ifndef XPAR_AXI_GPIO_SW_BASEADDR
#define XPAR_AXI_GPIO_SW_BASEADDR 0x80050000
#endif
#define PEDAL_GPIO_CH 1

/* Same tables as rtl/ctrl/switch_ctrl.sv and docs/switch_map.md */
static const int drive_gain[4]   = {1, 2, 4, 8};          /* SW3:SW2 */
static const int crush_bits[4]   = {24, 8, 4, 2};         /* SW5:SW4 */
static const int crush_factor[4] = {1, 4, 8, 16};         /* SW7:SW6 */
#define FS_KHZ (PEDAL_FS_HZ / 1000)
static const int gate_db[4]      = PEDAL_GATE_THRESHOLDS_DBFS;  /* pedal_params.h, generated */

static XGpio Pedal_Gpio;
static u32   last_value = 0xFFFFFFFF;

int pedal_status_init(void){
    if (XGpio_Initialize(&Pedal_Gpio, XPAR_AXI_GPIO_SW_BASEADDR) != XST_SUCCESS) {
        xil_printf("Pedal switch GPIO initialization failed\r\n");
        return XST_FAILURE;
    }
    XGpio_SetDataDirection(&Pedal_Gpio, PEDAL_GPIO_CH, 0xFFFF); /* all inputs */
    return XST_SUCCESS;
}

static void print_value(u32 v){
    char bits[10];
    int  k = 0;

    for (int i = 7; i >= 0; i--) {
        bits[k++] = (v >> i) & 1 ? '1' : '0';
        if (i == 4) bits[k++] = ' ';
    }
    bits[k] = '\0';

    xil_printf("[SW7..0 = %s]  Gate: ", bits);
    if (v & 0x100) xil_printf("ON %d dBFS", gate_db[(v >> 9) & 3]);
    else           xil_printf("off       ");
    xil_printf("  |  Distortion: ");
    if (v & 0x01)
        xil_printf("ON  drive x%d", drive_gain[(v >> 2) & 3]);
    else
        xil_printf("off         ");

    xil_printf("  |  Bitcrusher: ");
    if (v & 0x02) {
        int f = crush_factor[(v >> 6) & 3];
        xil_printf("ON  %d bit, ", crush_bits[(v >> 4) & 3]);
        if (f == 1) xil_printf("no downsampling");
        else        xil_printf("/%d (%d kHz)", f, FS_KHZ / f);
    } else {
        xil_printf("off");
    }
    xil_printf("\r\n");
}

void pedal_status_print(void){
    last_value = XGpio_DiscreteRead(&Pedal_Gpio, PEDAL_GPIO_CH) & 0x7FF;
    print_value(last_value);
}

void pedal_status_poll(void){
    u32 v = XGpio_DiscreteRead(&Pedal_Gpio, PEDAL_GPIO_CH) & 0x7FF;
    if (v != last_value) {
        last_value = v;
        print_value(v);
    }
}
