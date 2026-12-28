#include "csmc.h"
#include <string.h>

// The layout is fixed by the AppleSMC driver (80 bytes); keep it in C so the compiler
// produces the padding the driver expects.
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVersion;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key;
    SMCVersion version;
    SMCPLimit pLimit;
    SMCKeyInfo keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCMessage;

_Static_assert(sizeof(SMCMessage) == 80, "AppleSMC expects an 80-byte message");

enum { kSelector = 2, kReadKey = 5, kWriteKey = 6, kKeyAtIndex = 8, kKeyInfo = 9 };

static int smc_call(io_connect_t connection, const SMCMessage *in, SMCMessage *out) {
    size_t size = sizeof(SMCMessage);
    memset(out, 0, size);
    kern_return_t kr = IOConnectCallStructMethod(connection, kSelector, in, sizeof(SMCMessage), out, &size);
    if (kr != KERN_SUCCESS) return -1;
    return out->result;
}

int csmc_open(io_connect_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return -1;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, connection);
    IOObjectRelease(service);
    return kr == KERN_SUCCESS ? 0 : -1;
}

void csmc_close(io_connect_t connection) { IOServiceClose(connection); }

int csmc_key_info(io_connect_t connection, uint32_t key, CSMCValue *info) {
    SMCMessage in = {0}, out;
    in.key = key;
    in.data8 = kKeyInfo;
    int result = smc_call(connection, &in, &out);
    if (result) return result;
    info->size = out.keyInfo.dataSize;
    info->type = out.keyInfo.dataType;
    return 0;
}

int csmc_read(io_connect_t connection, uint32_t key, CSMCValue *value) {
    SMCMessage in = {0}, out;
    in.key = key;
    in.keyInfo.dataSize = value->size;
    in.data8 = kReadKey;
    int result = smc_call(connection, &in, &out);
    if (result) return result;
    memcpy(value->bytes, out.bytes, sizeof(value->bytes));
    return 0;
}

int csmc_write(io_connect_t connection, uint32_t key, const CSMCValue *value) {
    SMCMessage in = {0}, out;
    in.key = key;
    in.keyInfo.dataSize = value->size;
    in.data8 = kWriteKey;
    memcpy(in.bytes, value->bytes, sizeof(in.bytes));
    return smc_call(connection, &in, &out);
}

int csmc_key_at(io_connect_t connection, uint32_t index, uint32_t *key) {
    SMCMessage in = {0}, out;
    in.data8 = kKeyAtIndex;
    in.data32 = index;
    int result = smc_call(connection, &in, &out);
    if (result) return result;
    *key = out.key;
    return 0;
}
