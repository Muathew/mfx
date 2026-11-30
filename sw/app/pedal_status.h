#ifndef PEDAL_STATUS_H
#define PEDAL_STATUS_H

/*
 * Pedal status on the UART.
 *
 * The PL exposes the debounced slide-switch value the pedals actually use (aud_switch_ctrl ->
 * pedal_setting -> axi_gpio_sw). pedal_status_poll() prints the decoded settings when it changes.
 * Decode = rtl/ctrl/switch_ctrl.sv / docs/switch_map.md.
 */

int  pedal_status_init(void);
void pedal_status_poll(void);           /* call regularly; prints on change */
void pedal_status_print(void);          /* print the current settings */

#endif
