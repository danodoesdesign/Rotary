#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <math.h>
#include <unistd.h>
#include "Driver/Packet.h"
#include <stdlib.h>
#define MIC_NAME @"Rotary — Siri Remote"
#define MIC_UID @"org.example.review.Rotary.A1513.stream"
#define SZ 65536
static AudioUnit unit;
static AudioObjectID tap, aggregate, source;
static float ring[SZ];
static atomic_uint rd, wr;
static atomic_bool enabled;
static _Atomic(unsigned int) renders;
static OSStatus readProp(AudioObjectID obj, UInt32 key, void *p, UInt32 size) {
    AudioObjectPropertyAddress a={key,kAudioObjectPropertyScopeGlobal,0};
    return AudioObjectGetPropertyData(obj,&a,0,NULL,&size,p);
}
static AudioObjectID findDevice(CFStringRef uid) {
    AudioObjectID obj=0;
    AudioObjectPropertyAddress a={kAudioHardwarePropertyTranslateUIDToDevice,kAudioObjectPropertyScopeGlobal,0};
    UInt32 n=sizeof obj;
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,sizeof uid,&uid,&n,&obj)) return 0;
    return obj;
}
static AudioObjectID driver;
static RotaryPacket session;
static AudioObjectID lookup(void) { return findDevice((__bridge CFStringRef)MIC_UID); }
int input_uses_driver(void) { return driver != 0; }

static int driverValid(void) {
    if (!driver || findDevice(CFSTR(ROTARY_UID)) != driver) return 0;
    // The client HAL reports the system object as our device's owner.
    // Verify membership against the registered plug-in's device list.
    CFStringRef bundle = CFSTR("org.example.review.Rotary.MicrophoneDriver");
    AudioObjectPropertyAddress key = {
        kAudioHardwarePropertyTranslateBundleIDToPlugIn, kAudioObjectPropertyScopeGlobal, 0
    };
    AudioObjectID plugin = 0, published = 0;
    UInt32 bytes = sizeof plugin;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject,&key,sizeof bundle,&bundle,
                                   &bytes,&plugin) || !plugin) return 0;
    key.mSelector = kAudioPlugInPropertyDeviceList;
    bytes = sizeof published;
    if (AudioObjectGetPropertyData(plugin,&key,0,NULL,&bytes,&published) ||
        bytes != sizeof published || published != driver) return 0;
    AudioObjectPropertyAddress a = {ROTARY_PROPERTY, kAudioObjectPropertyScopeGlobal, 0};
    Boolean writable = false;
    UInt32 alive = 0, eligible = 0, size = sizeof eligible;
    AudioObjectPropertyAddress input = {
        kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioObjectPropertyScopeInput, 0
    };
    return !AudioObjectIsPropertySettable(driver,&a,&writable) && writable &&
        !readProp(driver,kAudioDevicePropertyDeviceIsAlive,&alive,sizeof alive) && alive &&
        !AudioObjectGetPropertyData(driver,&input,0,NULL,&size,&eligible) && eligible;
}

// Control operations and packet submission run only on the worker's pipe
// thread. The driver's real-time thread never waits on this call.
static int transmit(uint32_t operation, const int16_t *pcm) {
    RotaryPacket packet = session;
    packet.operation = operation;
    if (pcm) memcpy(packet.samples,pcm,sizeof packet.samples);
    CFDataRef data = CFDataCreate(NULL,(const UInt8 *)&packet,sizeof packet);
    if (!data) return -1;
    AudioObjectPropertyAddress a = {ROTARY_PROPERTY,kAudioObjectPropertyScopeGlobal,0};
    OSStatus result = AudioObjectSetPropertyData(driver,&a,0,NULL,sizeof data,&data);
    CFRelease(data);
    return result == noErr ? 0 : -1;
}

static int endSession(void) {
    if (!session.operation) return 0;
    int status = transmit(RotaryEnd,NULL);
    memset(&session,0,sizeof session);
    return status;
}

static OSStatus render(void *ctx, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *stamp,
                       UInt32 bus,UInt32 frames, AudioBufferList *buffers) {
    unsigned r=atomic_load(&rd),w=atomic_load(&wr);
    BOOL active=atomic_load(&enabled);
    unsigned used=active ? MIN(frames,w-r) : 0;
    for(unsigned ch=0; ch<buffers->mNumberBuffers; ch++){
        AudioBuffer *b=&buffers->mBuffers[ch];
        float *dst=b->mData;
        if (!dst) continue;
        memset(dst,0,b->mDataByteSize);
        for(unsigned i=0;i<used && i<b->mDataByteSize/sizeof(float);i++) dst[i]=ring[(r+i)%SZ];
    }
    for(unsigned i=0;i<used;i++) ring[(r+i)%SZ]=0;
    atomic_store(&rd,r+used);
    atomic_fetch_add(&renders,1);
    return 0;
}
int input_valid(void) {
    @autoreleasepool {
        if(!tap || !source) return 0;
        void *d=NULL;
        if(readProp(tap,kAudioTapPropertyDescription,&d,sizeof d) || !d) return 0;
        CATapDescription *desc=(__bridge_transfer CATapDescription *)d;
        return desc.muteBehavior==CATapMuted && !desc.exclusive &&
            [desc.processes isEqualToArray:@[@(source)]];
    }
}
void input_close(void) {
    if (driver) { endSession(); driver = 0; return; }
    atomic_store(&enabled,false);
    if(unit) {
        AudioOutputUnitStop(unit);
        AudioUnitUninitialize(unit);
        AudioComponentInstanceDispose(unit);
        unit=NULL;
    }
    memset(ring,0,sizeof ring);
    if(aggregate) {
        OSStatus err=AudioHardwareDestroyAggregateDevice(aggregate);
        fprintf(stderr,"Remove input: %d\n",(int)err);
        aggregate=0;
    }
    if(tap) {
        OSStatus err=AudioHardwareDestroyProcessTap(tap);
        fprintf(stderr,"Remove tap: %d\n",(int)err);
        tap=0;
    }
}
#define CHECK(op) do { OSStatus code=(op); if(code){fprintf(stderr,"Core Audio line %d error %d\n",__LINE__,(int)code);input_close(); return -__LINE__;} } while(0)
int input_open(void) {
    if (aggregate || driver || lookup()) return -1;
#ifdef ROTARY_HAL
    driver = findDevice(CFSTR(ROTARY_UID));
    // Never destroy a device owned by the audio server, or create two
    // different inputs with the same name if the plug-in is incompatible.
    if (driver) return driverValid() ? 0 : -7;
#endif
    atomic_store(&rd,0);atomic_store(&wr,0);
    AudioComponentDescription spec={kAudioUnitType_Output,kAudioUnitSubType_DefaultOutput,kAudioUnitManufacturer_Apple,0,0};
    AudioComponent comp=AudioComponentFindNext(NULL,&spec);
    if(!comp)return -2;
    CHECK(AudioComponentInstanceNew(comp,&unit));
    AudioStreamBasicDescription fmt={.mSampleRate=16000,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagsNativeFloatPacked|kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket=4,.mFramesPerPacket=1,.mBytesPerFrame=4,.mChannelsPerFrame=2,.mBitsPerChannel=32};
    CHECK(AudioUnitSetProperty(unit,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&fmt,sizeof fmt));
    AURenderCallbackStruct cb={render,NULL};
    CHECK(AudioUnitSetProperty(unit,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&cb,sizeof cb));
    CHECK(AudioUnitInitialize(unit));
    // The source is silent until Core Audio confirms an always-muted self-only tap.
    CHECK(AudioOutputUnitStart(unit));
    AudioObjectPropertyAddress a={kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,0};
    pid_t pid=getpid();UInt32 n=sizeof source;
    CHECK(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,sizeof pid,&pid,&n,&source));
    if(!source){input_close();return -3;}
    CATapDescription *desc=[[CATapDescription alloc] initMonoMixdownOfProcesses:@[@(source)]];
    desc.name=MIC_NAME;
    desc.privateTap=NO;
    desc.processRestoreEnabled=NO;
    desc.muteBehavior=CATapMuted;
    CHECK(AudioHardwareCreateProcessTap(desc,&tap));
    if(!input_valid()){input_close();return -4;}
    CFStringRef uid=NULL;
    CHECK(readProp(tap,kAudioTapPropertyUID,&uid,sizeof uid));
    if(!uid){input_close();return -5;}
    NSDictionary *props=@{ @kAudioAggregateDeviceNameKey:MIC_NAME,@kAudioAggregateDeviceUIDKey:MIC_UID,
        @kAudioAggregateDeviceIsPrivateKey:@NO,@kAudioAggregateDeviceSubDeviceListKey:@[],
        @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:CFBridgingRelease(uid),@kAudioSubTapDriftCompensationKey:@YES}]};
    CHECK(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)props,&aggregate));
    for(int i=0;i<80 && lookup()!=aggregate;i++) usleep(10000);
    if(!input_valid() || lookup()!=aggregate) {input_close();return -6;}
    return 0;
}
int input_available(void) {
    if (driver) return driverValid();
    return aggregate && lookup()==aggregate && input_valid();
}
// Keep the aggregate and self-only tap registered. Running the output unit
// during idle time would hold a PreventUserIdleSystemSleep assertion.
int input_resume(void) {
    if (driver) {
        if (!driverValid() || session.operation) return -1;
        arc4random_buf(session.session, sizeof session.session);
        if (transmit(RotaryBegin,NULL)) return -1;
        session.operation = RotaryBegin;
        return 0;
    }
    if(!unit || !input_available()) return -1;
    if(AudioOutputUnitStart(unit) != noErr) return -1;
    return input_available() ? 0 : -1;
}
int input_silence(void) {
    if (driver) return endSession();
    atomic_store(&enabled,false);
    if(!unit || AudioOutputUnitStop(unit) != noErr) return -1;
    memset(ring, 0, sizeof ring);
    atomic_store(&rd,0);
    atomic_store(&wr,0);
    return 0;
}
int input_write(const int16_t *pcm, unsigned frames) {
    if (driver) {
        if (!session.operation || !pcm || frames != RotarySamples ||
            findDevice(CFSTR(ROTARY_UID)) != driver) return -1;
        return transmit(RotaryWrite,pcm);
    }
    if(!input_valid() || !aggregate || lookup()!=aggregate) {atomic_store(&enabled,false);return -1;}
    unsigned r=atomic_load(&rd),w=atomic_load(&wr);
    if(frames>SZ-1-(w-r))return -2;
    for(unsigned i=0;i<frames;i++) ring[(w+i)%SZ]=pcm[i]/32768.0f;
    atomic_store(&wr,w+frames);
    atomic_store(&enabled,true);
    return 0;
}
int input_pending(void) {
    if (!driver) return (int)(atomic_load(&wr)-atomic_load(&rd));
    CFNumberRef count = NULL;
    if (readProp(driver,ROTARY_PROPERTY,&count,sizeof count) || !count) return -1;
    int result = -1;
    if (CFGetTypeID(count) == CFNumberGetTypeID())
        CFNumberGetValue(count,kCFNumberIntType,&result);
    CFRelease(count);
    return result;
}
