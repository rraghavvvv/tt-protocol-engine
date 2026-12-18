<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A small reprogrammable "protocol engine": a tiny custom processor that speaks
UART, SPI and I2C in software instead of having each one built in. A host
microcontroller loads a short program into the chip, and the chip's sequencer
runs it, moving bits between two FIFOs, shift registers and the pins.

Planned blocks: program memory (64 x 16-bit instructions), sequencer (program
counter, decoder, delay counter, clock divider, timeout), datapath (X, Y and
two shift registers), pin unit, TX/RX FIFOs and a host SPI interface.
A MEASURE instruction counts how long a pin stays high or low, so the chip can
detect baud rates automatically and decode pulse-length protocols.

Current status: work in progress. The design is still the template's example
(output = ui_in + uio_in) while the blocks are built and verified one by one.

## How to test

Current example: put values on ui_in and uio_in; uo_out shows their sum.
Final design: the host loads a program over SPI, then sends and receives bytes
through the FIFOs while the chip drives the protocol pins.

## External hardware

None yet. Final design: the Tiny Tapeout demo board's microcontroller as host,
plus a Pmod with pull-up resistors for I2C.
