#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

struct FunctionRecord {
    uint64_t name;
    uint64_t hash;
    const void* counters;
    const void* function;
    const void* values;
    uint32_t counterCount;
    uint16_t valueSites[2];
};

struct Header {
    uint64_t magic;
    uint64_t version;
    uint64_t recordCount;
    uint64_t paddingBeforeCounters;
    uint64_t counterCount;
    uint64_t paddingAfterCounters;
    uint64_t nameBytes;
    uint64_t counterAddress;
    uint64_t nameAddress;
    uint64_t lastValueKind;
};

extern const struct FunctionRecord firstRecord[] __asm__("__start___llvm_prf_data");
extern const struct FunctionRecord endOfRecords[] __asm__("__stop___llvm_prf_data");
extern const uint64_t firstCounter[] __asm__("__start___llvm_prf_cnts");
extern const uint64_t endOfCounters[] __asm__("__stop___llvm_prf_cnts");
extern const char firstName[] __asm__("__start___llvm_prf_names");
extern const char endOfNames[] __asm__("__stop___llvm_prf_names");

int __llvm_profile_runtime;

static const uint64_t kRawProfile = 0xff6c70726f667281;
static const uint64_t kRawProfileVersion = 5;

static int writeProfile(FILE* file)
{
    const size_t records = (size_t)(endOfRecords - firstRecord);
    const size_t counters = (size_t)(endOfCounters - firstCounter);
    const size_t names = (size_t)(endOfNames - firstName);
    const struct Header header = { kRawProfile, kRawProfileVersion, records, 0, counters, 0, names, (uintptr_t)firstCounter, (uintptr_t)firstName, 1 };
    const char padding[8] = { 0 };
    const size_t paddingSize = (8 - names % 8) % 8;
    return fwrite(&header, sizeof(header), 1, file) == 1
        && fwrite(firstRecord, sizeof(*firstRecord), records, file) == records
        && fwrite(firstCounter, sizeof(*firstCounter), counters, file) == counters
        && fwrite(firstName, 1, names, file) == names
        && fwrite(padding, 1, paddingSize, file) == paddingSize;
}

static void* writeRepeatedly(void* directory)
{
    char path[1024];
    char unfinished[1024];
    snprintf(path, sizeof(path), "%s/%d.profraw", (const char*)directory, (int)getpid());
    snprintf(unfinished, sizeof(unfinished), "%s/%d.unfinished", (const char*)directory, (int)getpid());
    for (;;) {
        sleep(1);
        FILE* file = fopen(unfinished, "wb");
        if (!file)
            continue;
        const int complete = writeProfile(file);
        if (fclose(file) == 0 && complete)
            rename(unfinished, path);
    }
    return NULL;
}

__attribute__((constructor)) static void startWriting(void)
{
    const char* directory = getenv("MATTERHORN_PROFILE");
    pthread_t thread;
    if (directory && *directory)
        pthread_create(&thread, NULL, writeRepeatedly, (void*)directory);
}
