#pragma once
#include <cutils/native_handle.h>
#include <stdint.h>
struct gralloc_handle_t {
    native_handle_t base;
    int prime_fd;
    int magic;
    uint32_t width;
    uint32_t height;
    uint32_t format;
    int usage;
    int name;
    uint32_t stride;
    uint64_t modifier;
    int data_owner;
    void *data;
};
