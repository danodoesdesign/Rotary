// Exercise the real worker's property calls against the isolated plug-in.
// Translate only the system UID lookup. All property data comes from Driver.c.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/AudioServerPlugIn.h>
#import <CoreAudio/CoreAudio.h>
#include <assert.h>
#include "Packet.h"

static AudioServerPlugInDriverRef plugin;
static pid_t sender;
typedef const AudioObjectPropertyAddress *Address;

static OSStatus readMock(AudioObjectID id, Address a, UInt32 qn, const void *q, UInt32 *size, void *result) {
    AudioObjectPropertyAddress key = *a;
    if (id == kAudioObjectSystemObject && key.mSelector == kAudioHardwarePropertyTranslateBundleIDToPlugIn) {
        CFStringRef bundle = NULL;
        key.mSelector = kAudioPlugInPropertyBundleID;
        UInt32 length = sizeof bundle;
        OSStatus rc = (*plugin)->GetPropertyData(plugin,kAudioObjectPlugInObject,sender,&key,
                                                 0,NULL,length,&length,&bundle);
        if (rc) return rc;
        assert(qn == sizeof bundle && *size == sizeof(AudioObjectID));
        *(AudioObjectID *)result = CFEqual(bundle, *(CFStringRef const *)q) ? kAudioObjectPlugInObject : 0;
        CFRelease(bundle);
        return noErr;
    }
    if (id == kAudioObjectSystemObject && key.mSelector == kAudioHardwarePropertyTranslateUIDToDevice) {
        id = kAudioObjectPlugInObject;
        key.mSelector = kAudioPlugInPropertyTranslateUIDToDevice;
    }
    return (*plugin)->GetPropertyData(plugin,id,sender,&key,qn,q,*size,size,result);
}
static OSStatus writeMock(AudioObjectID id, Address a, UInt32 qn, const void *q, UInt32 size, const void *data) {
    return (*plugin)->SetPropertyData(plugin,id,sender,a,qn,q,size,data);
}
static OSStatus writableMock(AudioObjectID id, Address a, Boolean *result) {
    return (*plugin)->IsPropertySettable(plugin,id,sender,a,result);
}
#define AudioObjectGetPropertyData readMock
#define AudioObjectSetPropertyData writeMock
#define AudioObjectIsPropertySettable writableMock
#define ROTARY_HAL 1
#include "../Input.m"

void checkWorker(AudioServerPlugInDriverRef d, pid_t pid) {
    plugin = d;
    sender = pid;
    @autoreleasepool {
        assert(findDevice(CFSTR(ROTARY_UID)) && !lookup());
        assert(!input_open() && input_uses_driver() && input_available());
        assert(!tap && !aggregate && !unit && !input_silence());
        int16_t frame[RotarySamples] = { -32768, 16384, 32767 };
        assert(input_write(frame,RotarySamples) != 0);
        assert(!(*d)->StartIO(d,driver,1));
        for (int i=0; i<3; i++) {
            assert(!input_resume() && !input_pending());
            assert(input_write(frame,RotarySamples-1) != 0);
            assert(!input_write(frame,RotarySamples) && input_pending()==RotarySamples);
            assert(!input_silence() && !input_pending());
        }
        assert(!input_resume());
        assert(!input_write(frame,RotarySamples));
        assert(!(*d)->StopIO(d,driver,1) && !input_pending());
        assert(!(*d)->StartIO(d,driver,2) && !input_pending());
        assert(!input_write(frame,RotarySamples));
        AudioObjectID id = driver;
        input_close();
        assert(!input_uses_driver() && id == findDevice(CFSTR(ROTARY_UID)));
        assert(!(*d)->StopIO(d,id,2));
        assert(!input_open() && !input_pending());
        input_close();
    }
    puts("Worker discovery, repeated holds, cancellation, lost listener and reopen OK.");
}
