#include "gpio_config.h"

XGpio Led_Gpio;

int led_shutdown(){
    int Status;

    Status = XGpio_Initialize(&Led_Gpio, LEDS_GPIO_BASEADDR);
    if (Status != XST_SUCCESS) {
		xil_printf("Gpio Initialization Failed\r\n");
		return XST_FAILURE;
	}
    
    /* Hardware reset assertion */
    XGpio_SetDataDirection(&Led_Gpio, LED_CH,  LED_MASK);    // all outputs
    XGpio_SetDataDirection(&Led_Gpio, RGB_CH,  RGB_MASK);    // all outputs
    XGpio_DiscreteWrite  (&Led_Gpio, LED_CH,  ~LED_MASK); // drive LEDs off
    XGpio_DiscreteWrite  (&Led_Gpio, RGB_CH,  ~RGB_MASK); // drive RGB off
}