// Fixed-format, input-only AudioServerPlugIn. Do not call the client HAL from here.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <Security/Security.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>
#include "Packet.h"

typedef AudioServerPlugInDriverRef Driver;
typedef AudioObjectID ID;
typedef const AudioObjectPropertyAddress *Address;
typedef const AudioServerPlugInIOCycleInfo *Cycle;
enum { Plugin = kAudioObjectPlugInObject, Device = 2, Stream = 3, Period = 512, Capacity = 65536 };
static AudioServerPlugInDriverInterface api;
static AudioServerPlugInDriverInterface *instance = &api;
static atomic_uint refs = 1, readers;
static atomic_bool active = true;
static AudioServerPlugInHostRef server;
static double ticksPerFrame;
static UInt64 origin;

// Serialized control writes, one real-time reader. No locks or allocations on
// the render thread. A flush invalidates a concurrent read before it commits.
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static atomic_ullong head, tail;
static _Atomic(int16_t) samples[Capacity];
static pid_t writer;
static uint8_t token[16];
_Static_assert(ATOMIC_SHORT_LOCK_FREE == 2 && ATOMIC_LLONG_LOCK_FREE == 2, "Lock-free I/O required");

static void flush(void) {
    atomic_store(&head, atomic_load(&tail));
    // Clear consumed slots as well as unread samples between holds.
    for (UInt32 i = 0; i < Capacity; i++)
        atomic_store_explicit(&samples[i], 0, memory_order_relaxed);
}

static void readAudio(float *out, UInt32 count) {
    memset(out, 0, sizeof(float) * count);
    if (!atomic_load(&active) || !atomic_load(&readers)) return;
    unsigned long long start = atomic_load(&head), available = atomic_load(&tail) - start;
    if (available > Capacity) return;
    UInt32 used = available < count ? (UInt32)available : count;
    for (UInt32 i = 0; i < used; i++)
        out[i] = atomic_load_explicit(&samples[(start+i)%Capacity], memory_order_relaxed) / 32768.f;
    if (!atomic_compare_exchange_strong(&head, &start, start + used))
        memset(out, 0, sizeof(float) * count);
}

static bool signedWorker(pid_t pid) {
    if (pid <= 0) return false;
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    // Ask for the running signature. The audio host cannot read the app bundle.
    const void *keys[] = { kSecGuestAttributePid, kSecGuestAttributeDynamicCode };
    const void *values[] = { number, kCFBooleanTrue };
    CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    SecCodeRef code = NULL;
    SecRequirementRef rule = NULL;
    bool ok = SecCodeCopyGuestWithAttributes(NULL, attrs, kSecCSDefaultFlags, &code) == errSecSuccess &&
        SecRequirementCreateWithString(CFSTR("anchor apple generic and identifier \"org.example.review.Rotary.Voice\" and certificate leaf[subject.OU] = \"" ROTARY_TEAM "\""),
            kSecCSDefaultFlags, &rule) == errSecSuccess &&
        SecCodeCheckValidity(code, kSecCSDefaultFlags, rule) == errSecSuccess;
    if (rule) CFRelease(rule);
    if (code) CFRelease(code);
    CFRelease(attrs);
    CFRelease(number);
    return ok;
}

static OSStatus receive(pid_t pid, CFDataRef bytes) {
    if (!bytes || CFGetTypeID(bytes) != CFDataGetTypeID() || CFDataGetLength(bytes) != sizeof(RotaryPacket))
        return kAudioHardwareBadPropertySizeError;
    RotaryPacket p;
    memcpy(&p, CFDataGetBytePtr(bytes), sizeof p);
    if (p.operation == RotaryBegin && !signedWorker(pid)) return kAudioHardwareIllegalOperationError;
    OSStatus status = noErr;
    pthread_mutex_lock(&lock);
    if (p.operation == RotaryBegin) {
        flush();
        writer = pid;
        memcpy(token, p.session, sizeof token);
    } else if (writer <= 0 || pid != writer || memcmp(token, p.session, sizeof token)) {
        status = kAudioHardwareIllegalOperationError;
    } else if (p.operation == RotaryEnd) {
        flush();
        writer = 0;
        memset(token, 0, sizeof token);
    } else if (p.operation == RotaryWrite) {
        // Never replay a hold that happened before an app opened this input.
        if (atomic_load(&readers) && atomic_load(&active)) {
            UInt64 end = atomic_load(&tail);
            if (end - atomic_load(&head) > Capacity - RotarySamples) status = kAudioHardwareNotReadyError;
            else {
                for (UInt32 i = 0; i < RotarySamples; i++)
                    atomic_store_explicit(&samples[(end+i)%Capacity], p.samples[i], memory_order_relaxed);
                atomic_store(&tail, end + RotarySamples);
            }
        }
    } else status = kAudioHardwareIllegalOperationError;
    pthread_mutex_unlock(&lock);
    return status;
}

static ULONG add(void *self) { return atomic_fetch_add(&refs, 1) + 1; }
static ULONG drop(void *self) { return atomic_fetch_sub(&refs, 1) - 1; }
static HRESULT query(void *self, REFIID iid, LPVOID *out) {
    if (!out) return E_POINTER;
    *out = NULL;
    CFUUIDRef uuid = CFUUIDCreateFromUUIDBytes(NULL, iid);
    bool ok = CFEqual(uuid, IUnknownUUID) || CFEqual(uuid, kAudioServerPlugInDriverInterfaceUUID);
    CFRelease(uuid);
    if (!ok) return E_NOINTERFACE;
    *out = &instance;
    add(self);
    return S_OK;
}

__attribute__((visibility("default")))
void *RotaryFactory(CFAllocatorRef allocator, CFUUIDRef type) {
    if (!type || !CFEqual(type, kAudioServerPlugInTypeUUID)) return NULL;
    add(&instance);
    return &instance;
}

static OSStatus initialize(Driver d, AudioServerPlugInHostRef host) {
    server = host;
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    ticksPerFrame = (1e9 / RotaryRate) * timebase.denom / timebase.numer;
    origin = mach_absolute_time();
    return noErr;
}
static OSStatus create(Driver d, CFDictionaryRef dict, const AudioServerPlugInClientInfo *info, ID *obj) {
    return kAudioHardwareUnsupportedOperationError;
}
static OSStatus destroy(Driver d, ID obj) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus client(Driver d, ID obj, const AudioServerPlugInClientInfo *info) {
    return obj == Device ? noErr : kAudioHardwareBadDeviceError;
}
static OSStatus config(Driver d, ID obj, UInt64 action, void *info) {
    return obj == Device ? noErr : kAudioHardwareBadDeviceError;
}

static const AudioStreamBasicDescription format = {
    .mSampleRate = RotaryRate, .mFormatID = kAudioFormatLinearPCM,
    .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mFramesPerPacket = 1,
    .mBytesPerPacket = 4, .mBytesPerFrame = 4, .mChannelsPerFrame = 1, .mBitsPerChannel = 32
};

// Keep discovery, sizing and reads consistent by using one property table.
// A null result is a size query, with no allocations or retained objects.
static OSStatus property(ID obj, Address a, UInt32 qsize, const void *qualifier,
                         UInt32 capacity, UInt32 *size, void *out) {
    *size = 0;
    if (obj < Plugin || obj > Stream) return kAudioHardwareBadObjectError;
    if (a->mElement != kAudioObjectPropertyElementMain) return kAudioHardwareUnknownPropertyError;
    bool input = a->mScope == kAudioObjectPropertyScopeInput;
    bool output = a->mScope == kAudioObjectPropertyScopeOutput;
    if (!input && !output && a->mScope != kAudioObjectPropertyScopeGlobal) return kAudioHardwareUnknownPropertyError;
    UInt32 key = a->mSelector;
    #define RETURN(type, value) do { \
        *size = sizeof(type); if (!out) return noErr; \
        if (capacity < *size) return kAudioHardwareBadPropertySizeError; \
        type result = (value); memcpy(out, &result, *size); return noErr; \
    } while (0)
    #define NUM(x) RETURN(UInt32, x)
    #define STR(x) RETURN(CFStringRef, CFRetain(x))
    switch (key) {
        case kAudioObjectPropertyBaseClass: NUM(kAudioObjectClassID);
        case kAudioObjectPropertyClass:
            NUM(obj == Plugin ? kAudioPlugInClassID : obj == Device ? kAudioDeviceClassID : kAudioStreamClassID);
        case kAudioObjectPropertyOwner: NUM(obj == Plugin ? kAudioObjectUnknown : obj == Device ? Plugin : Device);
        case kAudioObjectPropertyManufacturer: STR(CFSTR("Rotary"));
        case kAudioObjectPropertyName: STR(obj == Plugin ? CFSTR("Rotary") : CFSTR(ROTARY_NAME));
        case kAudioObjectPropertyOwnedObjects:
            if (obj == Stream || output) return noErr;
            NUM(obj == Plugin ? Device : Stream);
    }
    if (obj == Plugin) switch (key) {
        case kAudioPlugInPropertyBundleID: STR(CFSTR("org.example.review.Rotary.MicrophoneDriver"));
        case kAudioPlugInPropertyResourceBundle: STR(CFSTR(""));
        case kAudioPlugInPropertyDeviceList: NUM(Device);
        case kAudioPlugInPropertyBoxList:
        case kAudioPlugInPropertyClockDeviceList: return noErr;
        case kAudioPlugInPropertyTranslateUIDToBox:
        case kAudioPlugInPropertyTranslateUIDToClockDevice: NUM(kAudioObjectUnknown);
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            if (!out) NUM(0);
            if (!qualifier || qsize != sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            CFStringRef uid;
            memcpy(&uid, qualifier, sizeof uid);
            NUM(uid && CFEqual(uid, CFSTR(ROTARY_UID)) ? Device : kAudioObjectUnknown);
        }
    }
    if (obj == Device) switch (key) {
        case kAudioDevicePropertyDeviceUID: STR(CFSTR(ROTARY_UID));
        case kAudioDevicePropertyModelUID: STR(CFSTR(ROTARY_UID ".model"));
        case kAudioDevicePropertyTransportType: NUM(kAudioDeviceTransportTypeVirtual);
        case kAudioDevicePropertyRelatedDevices: NUM(Device);
        case kAudioDevicePropertyDeviceIsAlive: NUM(1);
        case kAudioDevicePropertyDeviceIsRunning: NUM(atomic_load(&readers) > 0);
        case kAudioDevicePropertyDeviceCanBeDefaultDevice: NUM(input);
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        case kAudioDevicePropertyIsHidden:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyClockDomain: NUM(0);
        case kAudioDevicePropertyStreams:
            if (output) return noErr;
            NUM(Stream);
        case kAudioObjectPropertyControlList: return noErr;
        case kAudioDevicePropertyNominalSampleRate: RETURN(Float64, RotaryRate);
        case kAudioDevicePropertyAvailableNominalSampleRates:
            RETURN(AudioValueRange, ((AudioValueRange){RotaryRate, RotaryRate}));
        case kAudioDevicePropertyZeroTimeStampPeriod: NUM(Period);
        case kAudioDevicePropertyPreferredChannelLayout: {
            if (!input) return kAudioHardwareUnknownPropertyError;
            AudioChannelLayout layout = { .mChannelLayoutTag = kAudioChannelLayoutTag_Mono };
            *size = offsetof(AudioChannelLayout, mChannelDescriptions);
            if (!out) return noErr;
            if (capacity < *size) return kAudioHardwareBadPropertySizeError;
            memcpy(out, &layout, *size);
            return noErr;
        }
        case kAudioObjectPropertyCustomPropertyInfoList:
            RETURN(AudioServerPlugInCustomPropertyInfo, ((AudioServerPlugInCustomPropertyInfo){
                ROTARY_PROPERTY, kAudioServerPlugInCustomPropertyDataTypeCFPropertyList,
                kAudioServerPlugInCustomPropertyDataTypeNone }));
        case ROTARY_PROPERTY: {
            // Readback exposes only queue depth, never audio or the session token.
            UInt64 start = atomic_load(&head);
            SInt64 pending = atomic_load(&tail) - start;
            RETURN(CFNumberRef, CFNumberCreate(NULL, kCFNumberSInt64Type, &pending));
        }
    }
    if (obj == Stream) switch (key) {
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyStartingChannel: NUM(1);
        case kAudioStreamPropertyIsActive: NUM(atomic_load(&active));
        case kAudioStreamPropertyTerminalType: NUM(kAudioStreamTerminalTypeMicrophone);
        case kAudioStreamPropertyLatency: NUM(0);
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat: RETURN(AudioStreamBasicDescription, format);
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            RETURN(AudioStreamRangedDescription, ((AudioStreamRangedDescription){format,{RotaryRate,RotaryRate}}));
    }
    return kAudioHardwareUnknownPropertyError;
    #undef STR
    #undef NUM
    #undef RETURN
}

static Boolean has(Driver d, ID obj, pid_t pid, Address a) {
    UInt32 n;
    return property(obj,a,0,NULL,0,&n,NULL) == noErr;
}
static OSStatus settable(Driver d, ID obj, pid_t pid, Address a, Boolean *result) {
    if (!has(d,obj,pid,a)) return kAudioHardwareUnknownPropertyError;
    *result = (obj == Device && a->mSelector == ROTARY_PROPERTY) ||
              (obj == Stream && a->mSelector == kAudioStreamPropertyIsActive);
    return noErr;
}
static OSStatus sizeOf(Driver d, ID obj, pid_t pid, Address a, UInt32 qs, const void *q, UInt32 *size) {
    return property(obj,a,qs,q,0,size,NULL);
}
static OSStatus get(Driver d, ID obj, pid_t pid, Address a, UInt32 qs, const void *q,
                    UInt32 cap, UInt32 *size, void *out) {
    return property(obj,a,qs,q,cap,size,out);
}
static OSStatus set(Driver d, ID obj, pid_t pid, Address a, UInt32 qs, const void *q,
                    UInt32 n, const void *data) {
    Boolean writable = false;
    OSStatus status = settable(d,obj,pid,a,&writable);
    if (status) return status;
    if (!writable) return kAudioHardwareIllegalOperationError;
    if (!data) return kAudioHardwareBadPropertySizeError;
    if (obj == Device) {
        if (n != sizeof(CFPropertyListRef)) return kAudioHardwareBadPropertySizeError;
        CFDataRef packet;
        memcpy(&packet, data, sizeof packet);
        return receive(pid,packet);
    }
    if (n != sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
    UInt32 value;
    memcpy(&value,data,n);
    pthread_mutex_lock(&lock);
    bool changed = atomic_exchange(&active, value != 0) != (value != 0);
    if (!value) flush();
    pthread_mutex_unlock(&lock);
    if (changed && server && server->PropertiesChanged) server->PropertiesChanged(server, Stream, 1, a);
    return noErr;
}

static OSStatus start(Driver d, ID obj, UInt32 clientID) {
    if (obj != Device) return kAudioHardwareBadDeviceError;
    pthread_mutex_lock(&lock);
    if (!atomic_load(&readers)) flush();
    atomic_fetch_add(&readers, 1);
    pthread_mutex_unlock(&lock);
    return noErr;
}
static OSStatus stop(Driver d, ID obj, UInt32 clientID) {
    if (obj != Device) return kAudioHardwareBadDeviceError;
    pthread_mutex_lock(&lock);
    if (atomic_load(&readers) && atomic_fetch_sub(&readers, 1) == 1) flush();
    pthread_mutex_unlock(&lock);
    return noErr;
}
static OSStatus timestamp(Driver d, ID obj, UInt32 clientID, Float64 *sample, UInt64 *host, UInt64 *seed) {
    if (obj != Device) return kAudioHardwareBadDeviceError;
    UInt64 periods = (UInt64)((mach_absolute_time() - origin) / (ticksPerFrame * Period));
    *sample = periods * Period;
    *host = origin + (UInt64)(*sample * ticksPerFrame);
    *seed = 1;
    return noErr;
}
static OSStatus will(Driver d, ID obj, UInt32 clientID, UInt32 op, Boolean *yes, Boolean *inPlace) {
    if (obj != Device) return kAudioHardwareBadDeviceError;
    *yes = op == kAudioServerPlugInIOOperationReadInput;
    *inPlace = true;
    return noErr;
}
static OSStatus boundary(Driver d, ID obj, UInt32 clientID, UInt32 op, UInt32 count, Cycle cycle) {
    return obj == Device ? noErr : kAudioHardwareBadDeviceError;
}
static OSStatus render(Driver d, ID obj, ID stream, UInt32 clientID, UInt32 op,
                       UInt32 count, Cycle cycle, void *main, void *unused) {
    if (obj != Device || stream != Stream) return kAudioHardwareBadStreamError;
    if (op != kAudioServerPlugInIOOperationReadInput || !main) return kAudioHardwareIllegalOperationError;
    readAudio(main, count);
    return noErr;
}

static AudioServerPlugInDriverInterface api = {
    .QueryInterface = query, .AddRef = add, .Release = drop, .Initialize = initialize,
    .CreateDevice = create, .DestroyDevice = destroy, .AddDeviceClient = client, .RemoveDeviceClient = client,
    .PerformDeviceConfigurationChange = config, .AbortDeviceConfigurationChange = config,
    .HasProperty = has, .IsPropertySettable = settable, .GetPropertyDataSize = sizeOf,
    .GetPropertyData = get, .SetPropertyData = set, .StartIO = start, .StopIO = stop,
    .GetZeroTimeStamp = timestamp, .WillDoIOOperation = will, .BeginIOOperation = boundary,
    .DoIOOperation = render, .EndIOOperation = boundary
};
