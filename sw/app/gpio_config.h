#ifndef GPIO_CONFIG_H
#define GPIO_CONFIG_H

#include "xgpio.h"
#include "xparameters.h"

#define LEDS_GPIO_BASEADDR  XPAR_AXI_GPIO_LED_BASEADDR
#define LED_CH 1
#define LED_MASK 0xFF
#define RGB_CH 2
#define RGB_MASK 0xFFF


int led_shutdown(void);

#endif