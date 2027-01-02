#pragma once
#include <stdint.h>
typedef struct Meter Meter;
Meter *open_meter(void);
void close_meter(Meter *);
int decode_frame(Meter *, const uint8_t *, int, double *, int16_t *);

int input_open(void);
int input_uses_driver(void);
void input_close(void);
int input_pending(void);
int input_write(const int16_t *, unsigned);


int input_available(void);
int input_silence(void);
int input_resume(void);
