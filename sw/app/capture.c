#include "capture.h"
#include "pedal_params.h"
#include "xil_cache.h"
#include "xil_io.h"
#include "xstatus.h"
#include <xil_printf.h>

/* aud_capture registers (address assigned by scripts/add_pedal_chain.tcl) */
#ifndef CAPTURE_BASEADDR
#define CAPTURE_BASEADDR    0x80060000u
#endif
#define CAP_CTRL            0x00
#define CAP_STATUS          0x04
#define CAP_DRY_DATA        0x08
#define CAP_WET_DATA        0x0C
#define CAP_ID              0x18
#define CAP_ID_VALUE        0x4D464358u
#define CAP_ENABLE          0x1u
#define CAP_CLEAR           0x2u

#define MBOX_MAGIC          0x4D465852u

typedef struct {
    u32 magic, version, cmd_seq, req_frames, state, done_seq;
    u32 dry_words, wet_words, overflow, dry_addr, wet_addr, max_frames, fs;
    u32 reserved[3];
} capture_mbox_t;

enum { ST_IDLE = 0, ST_RECORDING = 1, ST_DONE = 2 };

static volatile capture_mbox_t *const mbox = (volatile capture_mbox_t *)CAPTURE_MBOX_ADDR;
static u32 *const dry_buf = (u32 *)CAPTURE_DRY_ADDR;
static u32 *const wet_buf = (u32 *)CAPTURE_WET_ADDR;
static u32 last_seq, target_words, n_dry, n_wet;
static int present, recording;

static void mbox_sync(void) { Xil_DCacheFlushRange((INTPTR)mbox, sizeof(capture_mbox_t)); }

int capture_init(void){
    present = (Xil_In32(CAPTURE_BASEADDR + CAP_ID) == CAP_ID_VALUE);
    if (!present) {
        xil_printf("Audio capture block not found (old bitstream?) - recording disabled\r\n");
        return XST_FAILURE;
    }
    Xil_Out32(CAPTURE_BASEADDR + CAP_CTRL, CAP_CLEAR);
    mbox->magic      = MBOX_MAGIC;
    mbox->version    = 1;
    mbox->cmd_seq    = 0;
    mbox->req_frames = 0;
    mbox->state      = ST_IDLE;
    mbox->done_seq   = 0;
    mbox->dry_words  = 0;
    mbox->wet_words  = 0;
    mbox->overflow   = 0;
    mbox->dry_addr   = CAPTURE_DRY_ADDR;
    mbox->wet_addr   = CAPTURE_WET_ADDR;
    mbox->max_frames = CAPTURE_MAX_FRAMES;
    mbox->fs         = PEDAL_FS_HZ;
    mbox_sync();
    last_seq = 0;
    return XST_SUCCESS;
}

int capture_busy(void){ return recording; }

static void start(void){
    u32 frames = mbox->req_frames;
    if (frames == 0 || frames > CAPTURE_MAX_FRAMES) frames = CAPTURE_MAX_FRAMES;
    target_words = 2 * frames;
    n_dry = n_wet = 0;
    xil_printf("Recording %d.%d s (dry + wet) ...\r\n", (int)(frames / PEDAL_FS_HZ),
               (int)((frames % PEDAL_FS_HZ) * 10 / PEDAL_FS_HZ));
    mbox->state     = ST_RECORDING;
    mbox->dry_words = 0;
    mbox->wet_words = 0;
    mbox->overflow  = 0;
    mbox_sync();
    Xil_Out32(CAPTURE_BASEADDR + CAP_CTRL, CAP_CLEAR);   /* empty FIFOs, then start clean */
    Xil_Out32(CAPTURE_BASEADDR + CAP_CTRL, CAP_ENABLE);
    recording = 1;
}

static void finish(void){
    u32 ovf;
    Xil_Out32(CAPTURE_BASEADDR + CAP_CTRL, 0);
    ovf = Xil_In32(CAPTURE_BASEADDR + CAP_STATUS) & 3u;
    Xil_DCacheFlushRange((INTPTR)dry_buf, n_dry * 4);
    Xil_DCacheFlushRange((INTPTR)wet_buf, n_wet * 4);
    mbox->dry_words = n_dry;
    mbox->wet_words = n_wet;
    mbox->overflow  = ovf;
    mbox->done_seq  = last_seq;
    mbox->state     = ST_DONE;
    mbox_sync();
    recording = 0;
    xil_printf("Recording done: %d frames%s\r\n", (int)(n_dry / 2),
               ovf ? " (WARNING: samples lost, FIFO overflow)" : "");
}

void capture_poll(void){
    if (!present) return;

    if (!recording) {
        mbox_sync();                                     /* see what the PC wrote over JTAG */
        if (mbox->cmd_seq != last_seq) {
            last_seq = mbox->cmd_seq;
            start();
        }
        return;
    }

    /* drain both FIFOs; each read pops one sample, bit 31 = valid */
    for (;;) {
        u32 d = Xil_In32(CAPTURE_BASEADDR + CAP_DRY_DATA);
        if (!(d & 0x80000000u)) break;
        if (n_dry < target_words) dry_buf[n_dry++] = d;
    }
    for (;;) {
        u32 w = Xil_In32(CAPTURE_BASEADDR + CAP_WET_DATA);
        if (!(w & 0x80000000u)) break;
        if (n_wet < target_words) wet_buf[n_wet++] = w;
    }
    if (n_dry >= target_words && n_wet >= target_words)
        finish();
}
