#include "gpio_config.h"
#include "xparameters.h"
#include "platform.h"
#include "i2s.h"
#include "i2c.h"
#include "gpio_config.h"
#include "pedal_status.h"
#include "capture.h"
#include "xiltimer.h"
#include "xgpio.h"
#include <xil_printf.h>
#include <sleep.h>
#include <xstatus.h>

/* Constant definitions */
#define I2S_RX_DEVICE_BASEADDRESS XPAR_AUDIO_I2S_RECEIVER_0_BASEADDR
#define I2S_TX_DEVICE_BASEADDRESS XPAR_AUDIO_I2S_TRANSMITTER_0_BASEADDR 

#define AIC3104_ADDR 0x18
#define AIC3104_nRESET_BASEADDR XPAR_AUDIO_AXI_GPIO_AUDRESET_BASEADDR
#define AIC3104_nRESET 1
#define AIC3104_nRESET_CH 1



XGpio Aic_Gpio;

int main(void){

    init_platform();

    int Status;

    led_shutdown();
    
    Status = XGpio_Initialize(&Aic_Gpio, AIC3104_nRESET_BASEADDR);
    if (Status != XST_SUCCESS) {
		xil_printf("Gpio Initialization Failed\r\n");
		return XST_FAILURE;
	}
    
    /* Hardware reset assertion */
    XGpio_SetDataDirection(&Aic_Gpio, AIC3104_nRESET_CH, 0x0); 
    //XGpio_SetDataDirection(&Aic_Gpio, AIC3104_nRESET_CH, AIC3104_RESET);
    XGpio_DiscreteRead(&Aic_Gpio, AIC3104_nRESET_CH);
    Status &= ~AIC3104_nRESET;
    XGpio_DiscreteWrite(&Aic_Gpio, AIC3104_nRESET_CH, Status);

    usleep(10); // 10us for the codec's reset

    /* Hardware reset release, */
    Status = XGpio_DiscreteRead(&Aic_Gpio, AIC3104_nRESET_CH);
    Status |= AIC3104_nRESET; // Set only the reset bit
    XGpio_DiscreteWrite(&Aic_Gpio, AIC3104_nRESET_CH, Status);
    
    usleep(1000); // give codec time to settle
    
    Status = init_audio_config(I2S_RX_DEVICE_BASEADDRESS, I2S_TX_DEVICE_BASEADDRESS);
        if (Status != XST_SUCCESS){
        xil_printf("PL I2S IPs configuration failed!\r\n");
        return XST_FAILURE;
    }

    Status = init_i2c(AIC3104_ADDR);
    if (Status != XST_SUCCESS){
        xil_printf("I2C initialization failed!\r\n");
        return XST_FAILURE;
    }
    
    Status = audio_codec_init();
    if (Status != XST_SUCCESS){
        xil_printf("CODEC initialization failed!\r\n");
        return XST_FAILURE;
    }

    if (pedal_status_init() != XST_SUCCESS)
        return XST_FAILURE;

    capture_init();     /* recording for the PC over JTAG; optional */

    xil_printf("\r\nAUDIO CODEC LOOPBACK RUNNING! Pedal settings follow the switches and buttons:\r\n");
    pedal_status_print();

    /*
     * Main loop: drain the audio capture FIFOs as often as possible; every 20 ms check the
     * pedal settings (printed on change), every 10 s print them again so a terminal opened
     * later sees the state (not while recording).
     */
    XTime now, last_poll, last_print;
    XTime_GetTime(&last_poll);
    last_print = last_poll;
    while(1){
        capture_poll();
        XTime_GetTime(&now);
        if (now - last_poll >= COUNTS_PER_SECOND / 50) {
            last_poll = now;
            pedal_status_poll();
        }
        if (now - last_print >= 10 * (XTime)COUNTS_PER_SECOND) {
            last_print = now;
            if (!capture_busy()) pedal_status_print();
        }
    }

    cleanup_platform();
    
    return 0;
}

