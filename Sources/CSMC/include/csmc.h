#ifndef CSMC_H
#define CSMC_H

#include <IOKit/IOKitLib.h>
#include <stdint.h>

typedef struct {
    uint32_t size;
    uint32_t type;
    uint8_t bytes[32];
} CSMCValue;

/// 0 on success. Negative: the driver call failed. Positive: the SMC's own result code.
int csmc_open(io_connect_t *connection);
void csmc_close(io_connect_t connection);

/// Fills in only size and type.
int csmc_key_info(io_connect_t connection, uint32_t key, CSMCValue *info);
/// `value->size` must already hold the key's size (from csmc_key_info).
int csmc_read(io_connect_t connection, uint32_t key, CSMCValue *value);
int csmc_write(io_connect_t connection, uint32_t key, const CSMCValue *value);
/// Key at position `index` in the SMC's key table.
int csmc_key_at(io_connect_t connection, uint32_t index, uint32_t *key);

#endif
