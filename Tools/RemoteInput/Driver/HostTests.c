// Run the signed bundle through its public HAL interface without loading
// it into the system audio service. The client PID is supplied by this mock
// host, as it would be by the server. No device is opened by this process.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "Packet.h"

static AudioServerPlugInDriverRef d;
static AudioObjectID device, stream;
static const AudioObjectPropertyAddress bridge = {ROTARY_PROPERTY,kAudioObjectPropertyScopeGlobal,0};
static UInt32 scalar(AudioObjectID id, UInt32 key, UInt32 scope) {
    AudioObjectPropertyAddress a = {key,scope,0};
    UInt32 value = 0, size = 0;
    assert((*d)->HasProperty(d,id,getpid(),&a));
    assert(!(*d)->GetPropertyDataSize(d,id,getpid(),&a,0,NULL,&size));
    assert(size == sizeof value);
    assert(!(*d)->GetPropertyData(d,id,getpid(),&a,0,NULL,sizeof value,&size,&value));
    return value;
}
static OSStatus sendFrame(pid_t pid, const RotaryPacket *p, size_t count) {
    CFDataRef data = CFDataCreate(NULL, (const UInt8 *)p, count);
    OSStatus result = (*d)->SetPropertyData(d,device,pid,&bridge,0,NULL,sizeof data,&data);
    CFRelease(data);
    return result;
}
static int pending(void) {
    UInt32 size = 0;
    int n = -1;
    CFNumberRef result = NULL;
    assert(!(*d)->GetPropertyData(d,device,getpid(),&bridge,0,NULL,sizeof result,&size,&result));
    assert(result && CFNumberGetValue(result,kCFNumberIntType,&n));
    CFRelease(result);
    return n;
}
static void readBlock(float *data, UInt32 frames) {
    AudioServerPlugInIOCycleInfo c = {0};
    assert(!(*d)->DoIOOperation(d,device,stream,1,kAudioServerPlugInIOOperationReadInput,frames,&c,data,NULL));
}

extern void checkWorker(AudioServerPlugInDriverRef, pid_t);
int main(int argc, char **argv) {
    assert(argc == 3);
    pid_t worker = atoi(argv[2]);
    assert(worker > 0 && worker != getpid());
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL,(const UInt8 *)argv[1],strlen(argv[1]),true);
    CFPlugInRef plugin = CFPlugInCreate(NULL,url);
    assert(plugin);
    CFArrayRef factories = CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID,plugin);
    assert(factories && CFArrayGetCount(factories) == 1);
    CFUUIDRef factory = CFArrayGetValueAtIndex(factories,0);
    IUnknownVTbl **base = CFPlugInInstanceCreate(NULL,factory,kAudioServerPlugInTypeUUID);
    assert(base);
    assert(!(*base)->QueryInterface(base,CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),(void **)&d));
    (*base)->Release(base);
    AudioServerPlugInHostInterface host = {0};
    assert(!(*d)->Initialize(d,&host));
    UInt32 g = kAudioObjectPropertyScopeGlobal, in = kAudioObjectPropertyScopeInput, out = kAudioObjectPropertyScopeOutput;
    device = scalar(kAudioObjectPlugInObject,kAudioPlugInPropertyDeviceList,g);
    assert(scalar(device,kAudioObjectPropertyClass,g) == kAudioDeviceClassID);
    assert(scalar(device,kAudioDevicePropertyDeviceCanBeDefaultDevice,in) == 1);
    assert(scalar(device,kAudioDevicePropertyDeviceCanBeDefaultDevice,out) == 0);
    assert(scalar(device,kAudioDevicePropertyIsHidden,g) == 0);
    stream = scalar(device,kAudioDevicePropertyStreams,in);
    assert(scalar(stream,kAudioStreamPropertyTerminalType,g) == kAudioStreamTerminalTypeMicrophone);
    assert(scalar(stream,kAudioStreamPropertyDirection,g) == 1);
    UInt32 n = 0;
    AudioObjectPropertyAddress a = {kAudioDevicePropertyStreams,out,0};
    assert(!(*d)->GetPropertyDataSize(d,device,worker,&a,0,NULL,&n) && n == 0);
    a = (AudioObjectPropertyAddress){kAudioStreamPropertyPhysicalFormat,g,0};
    AudioStreamBasicDescription format = {0};
    assert(!(*d)->GetPropertyData(d,stream,worker,&a,0,NULL,sizeof format,&n,&format));
    assert(format.mChannelsPerFrame == 1 && format.mSampleRate == RotaryRate && format.mBytesPerFrame == 4);
    assert((*d)->GetPropertyData(d,stream,worker,&a,0,NULL,1,&n,&format) == kAudioHardwareBadPropertySizeError);
    printf("Signed factory and discovery OK. Default eligible input, mono 16 kHz, no output.\n");

    float block[512];
    RotaryPacket p = {.operation=RotaryBegin,.session={1,2,3}};
    assert(sendFrame(getpid(),&p,sizeof p) != 0);
    assert(sendFrame(worker,&p,sizeof p-1) != 0);
    assert(!sendFrame(worker,&p,sizeof p));
    p.operation = RotaryWrite;
    p.samples[0] = 32767;
    assert(!sendFrame(worker,&p,sizeof p) && !pending());
    assert(!(*d)->StartIO(d,device,1));
    readBlock(block,512);
    for (int i=0;i<512;i++) assert(block[i] == 0);
    assert(sendFrame(getpid(),&p,sizeof p) != 0);
    p.session[0]++;
    assert(sendFrame(worker,&p,sizeof p) != 0);
    p.session[0]--;
    Float64 time;
    UInt64 ticks,seed;
    assert(!(*d)->GetZeroTimeStamp(d,device,1,&time,&ticks,&seed));
    usleep(70000);
    Float64 later;
    UInt64 next,seq;
    assert(!(*d)->GetZeroTimeStamp(d,device,1,&later,&next,&seq));
    assert(next>ticks && later>time && seq==seed);
    for (int i=0;i<30000;i++) {
        for (int j=0;j<RotarySamples;j++) p.samples[j]=(int16_t)(i+j);
        assert(!sendFrame(worker,&p,sizeof p));
        assert(pending()==RotarySamples);
        readBlock(block,128);
        readBlock(block+128,192);
        for (int j=0;j<RotarySamples;j++) assert(block[j] == p.samples[j]/32768.f);
    }
    assert(!pending());
    assert(!sendFrame(worker,&p,sizeof p));
    p.operation = RotaryEnd;
    assert(!sendFrame(worker,&p,sizeof p) && !pending());
    readBlock(block,512);
    for (int j=0;j<512;j++) assert(block[j]==0);
    p.operation = RotaryWrite;
    assert(sendFrame(worker,&p,sizeof p) != 0);
    assert(!(*d)->StopIO(d,device,1));
    checkWorker(d,worker);
    (*d)->Release(d);
    CFRelease(factories);
    CFRelease(plugin);
    CFRelease(url);
    printf("30,000 synthetic frames OK. Rejected untrusted, malformed and stale writes. Silence before and after.\n");
    return 0;
}
