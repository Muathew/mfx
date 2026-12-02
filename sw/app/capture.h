#ifndef CAPTURE_H
#define CAPTURE_H

/*
 * Audio recording for the PC.
 *
 * The PL block aud_capture copies every dry (chain input) and wet (chain output) sample into
 * two FIFOs. While a recording runs, capture_poll() drains them into DDR. The PC starts a
 * recording, fetches it over JTAG and writes WAV files.
 *
 * Mailbox in DDR (CAPTURE_MBOX_ADDR), shared with the PC-side reader:
 *   word 0  magic       0x4D465852 "MFXR", written by the app at start-up
 *   word 1  version     1
 *   word 2  cmd_seq     PC: write a new value to start a recording
 *   word 3  req_frames  PC: stereo frames to record per stream (clamped to max_frames)
 *   word 4  state       0 idle, 1 recording, 2 done
 *   word 5  done_seq    cmd_seq of the finished recording
 *   word 6  dry_words   words written to the dry buffer (2 per stereo frame)
 *   word 7  wet_words
 *   word 8  overflow    bit 0 dry, bit 1 wet: samples were lost (FIFO full)
 *   word 9  dry_addr    buffer addresses
 *   word 10 wet_addr
 *   word 11 max_frames
 *   word 12 fs          sample rate (Hz)
 * Buffer words: [31] valid, [24] channel (0 L, 1 R), [23:0] signed sample.
 */

#define CAPTURE_MBOX_ADDR   0x20000000u
#define CAPTURE_DRY_ADDR    0x20010000u
#define CAPTURE_WET_ADDR    0x24010000u     /* 64 MiB per stream */
#define CAPTURE_MAX_FRAMES  (60u * 48000u)  /* 60 s; 2 words per frame = 23 MB */

int  capture_init(void);
void capture_poll(void);                    /* call as often as possible */
int  capture_busy(void);

#endif
