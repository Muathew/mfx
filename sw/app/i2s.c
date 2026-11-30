#include "i2s.h"
#include <xi2srx.h>
#include <xil_printf.h>
#include <xil_types.h>
#include <xstatus.h>


/* Variable definitions */
XI2s_Rx I2s_rx;		/* Instance of the I2S Receiver device */
XI2s_Tx I2s_tx;		/* Instance of the I2S Trasmitter device */

int init_i2s_rx(UINTPTR RX_BaseAddress){
    int Status;

    XI2srx_Config *Config;

    Config = XI2s_Rx_LookupConfig(RX_BaseAddress);
    if (Config == NULL){
        xil_printf("I2S RX ID look-up failed!\n\r");
        return XST_FAILURE;
    }
    
    Status = XI2s_Rx_CfgInitialize(&I2s_rx, Config, Config->BaseAddress);
    if (Status != XST_SUCCESS){
        xil_printf("I2S RX config failed!\n\r");
        return XST_FAILURE;
    }

    /* I2S clock configuration */
    Status = XI2s_Rx_SetSclkOutDiv(&I2s_rx, 12288000, 48000);

    if (Status != XST_SUCCESS){
        xil_printf("I2S clock configuration failed!\r\n");
        return XST_FAILURE;
    }

    /* I2S channel routing */
    Status = XI2s_Rx_SetChMux(&I2s_rx, XI2S_RX_CHID0, XI2S_RX_CHMUX_XI2S_01);
    
    if (Status != XST_SUCCESS){
        xil_printf("I2S RX channel mux failed!\r\n");
        return XST_FAILURE;
    }

    /* I2S Enable */
    XI2s_Rx_Enable(&I2s_rx, 1);

    return Status;
}

int init_i2s_tx(UINTPTR TX_BaseAddress){
    int Status;

    XI2stx_Config *Config;

    Config = XI2s_Tx_LookupConfig(TX_BaseAddress);
    if (Config == NULL){
        xil_printf("I2S TX ID look-up failed!\n\r");
        return XST_FAILURE;
    }
    
    Status = XI2s_Tx_CfgInitialize(&I2s_tx, Config, Config->BaseAddress);
    if (Status != XST_SUCCESS){
        xil_printf("I2S TX config failed!\n\r");
        return XST_FAILURE;
    }


    /* I2S channel routing */
    Status = XI2s_Tx_SetChMux(&I2s_tx, XI2S_TX_CHID0, XI2S_TX_CHMUX_AXIS_01);
    
    if (Status != XST_SUCCESS){
        xil_printf("I2S TX channel mux failed!\r\n");
        return XST_FAILURE;
    }

    /* I2S Enable */
    XI2s_Tx_Enable(&I2s_tx, 1);

    return Status;
}

int init_audio_config(UINTPTR RX_BaseAddress, UINTPTR TX_BaseAddress){
    int Status;
    Status = init_i2s_rx(RX_BaseAddress);
    if (Status != XST_SUCCESS) return XST_FAILURE;
    Status = init_i2s_tx(TX_BaseAddress);
    if (Status != XST_SUCCESS) return XST_FAILURE;
    xil_printf("I2S RX/TX successful!\n\r");
    return XST_SUCCESS;
}