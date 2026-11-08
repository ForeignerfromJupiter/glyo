// GlideRTSupport: lock-free atomics for Glide's real-time thread.
// C11 <stdatomic.h> wrappers, because Swift's Synchronization.Atomic needs macOS 15 and Glide supports macOS 14.
// Every function is static inline: no calls into the runtime, no allocation, no locks.
#ifndef GLIDE_RT_SUPPORT_H
#define GLIDE_RT_SUPPORT_H

#include <stdatomic.h>
#include <stdint.h>

static inline uint64_t glide_atomic_load_u64(const uint64_t *p) {
    return atomic_load_explicit((const _Atomic uint64_t *)p, memory_order_acquire);
}

static inline void glide_atomic_store_u64(uint64_t *p, uint64_t value) {
    atomic_store_explicit((_Atomic uint64_t *)p, value, memory_order_release);
}

/// Returns the value before the add.
static inline uint64_t glide_atomic_add_u64(uint64_t *p, uint64_t delta) {
    return atomic_fetch_add_explicit((_Atomic uint64_t *)p, delta, memory_order_acq_rel);
}

/// Returns 1 if `*p` equalled `expected` and was replaced by `desired`.
static inline int glide_atomic_cas_u64(uint64_t *p, uint64_t expected, uint64_t desired) {
    return atomic_compare_exchange_strong_explicit((_Atomic uint64_t *)p, &expected, desired,
                                                   memory_order_acq_rel, memory_order_acquire);
}

#endif
