// One gamepad for the PC: Crystall's touch controls and any controller of the iPad together (see pad.c)
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include "ihslib.h"
#include "ihslib/hid.h"

enum {
    PAD_A, PAD_B, PAD_X, PAD_Y, PAD_BACK, PAD_GUIDE, PAD_START, PAD_LS, PAD_RS, PAD_LB, PAD_RB,
    PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT
};

typedef struct {
    float lx, ly, rx, ry; // -1...1, up is positive
    float lt, rt;         // 0...1
    uint32_t buttons;     // 1 << PAD_...
} PadState;

void PadSet(PadState state);
// The PC has opened the gamepad
bool PadOpened(void);
IHS_HIDProvider *PadProviderCreate(void);
void PadProviderDestroy(IHS_HIDProvider *provider);

// Asks the Steam at this address whether it is there (its answer comes to the discovery callback)
bool AskHost(IHS_Client *client, const IHS_SocketAddress *address);

// Ends a session whose PC no longer answers
void StopSession(IHS_Session *session);
