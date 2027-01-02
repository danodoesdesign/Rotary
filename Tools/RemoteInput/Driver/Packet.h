#pragma once
#include <stdint.h>

// One 20 ms frame from the A1513. The control path uses a CFData property,
// so only the driver and the worker need this private wire format.
#define ROTARY_UID "org.example.review.Rotary.RemoteMicrophone"
#define ROTARY_NAME "Rotary — Siri Remote"
#define ROTARY_PROPERTY 'Rvm1'
enum { RotaryBegin = 1, RotaryWrite, RotaryEnd, RotarySamples = 320, RotaryRate = 16000 };
typedef struct {
    uint32_t operation;
    uint8_t session[16];
    int16_t samples[RotarySamples];
} RotaryPacket;
