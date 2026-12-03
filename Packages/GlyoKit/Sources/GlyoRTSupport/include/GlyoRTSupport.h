// GlyoRTSupport: lock-free atomics for Glyo's real-time thread.
// C11 <stdatomic.h> wrappers, because Swift's Synchronization.Atomic needs macOS 15 and Glyo supports macOS 14.
// Every function is static inline: no calls into the runtime, no allocation, no locks.
#ifndef GLYO_RT_SUPPORT_H
#define GLYO_RT_SUPPORT_H

#include <stdatomic.h>
#include <stdint.h>

static inline uint64_t glyo_atomic_load_u64(const uint64_t *p) {
    return atomic_load_explicit((const _Atomic uint64_t *)p, memory_order_acquire);
}

static inline void glyo_atomic_store_u64(uint64_t *p, uint64_t value) {
    atomic_store_explicit((_Atomic uint64_t *)p, value, memory_order_release);
}

/// Returns the value before the add.
static inline uint64_t glyo_atomic_add_u64(uint64_t *p, uint64_t delta) {
    return atomic_fetch_add_explicit((_Atomic uint64_t *)p, delta, memory_order_acq_rel);
}

/// Returns 1 if `*p` equalled `expected` and was replaced by `desired`.
static inline int glyo_atomic_cas_u64(uint64_t *p, uint64_t expected, uint64_t desired) {
    return atomic_compare_exchange_strong_explicit((_Atomic uint64_t *)p, &expected, desired,
                                                   memory_order_acq_rel, memory_order_acquire);
}

// MARK: Waking the main thread from the RT thread
//
// dispatch_source_merge_data on a DISPATCH_SOURCE_TYPE_DATA_ADD source is an atomic add plus a wake-up:
// no allocation, no lock. The source is passed as a plain pointer so Swift does no reference counting.
#include <dispatch/dispatch.h>

#if __has_feature(objc_arc)
#define GLYO_AS_SOURCE(p) ((__bridge dispatch_source_t)(p))
#else
#define GLYO_AS_SOURCE(p) ((dispatch_source_t)(p))
#endif

static inline void glyo_signal_source(void *source) {
    if (source != NULL) dispatch_source_merge_data(GLYO_AS_SOURCE(source), 1);
}

// MARK: Which device sent this event (private API, isolated here)
//
// macOS has no public way to tell which mouse produced a CGEvent. CoreGraphics keeps the original
// IOHIDEvent, and its sender ID is the registry ID of the device's HID event service. Both
// functions are private (LinearMouse and others use the same pair). If either ever disappears, Glyo
// falls back to one shared setting for all mice (see InputCore's TapSession). These are the only
// private symbols on the RT path; they're documented in docs/ARCHITECTURE.md.
#include <CoreGraphics/CoreGraphics.h>

typedef struct __GlyoIOHIDEvent *GlyoIOHIDEventRef;
extern GlyoIOHIDEventRef CGEventCopyIOHIDEvent(CGEventRef event) __attribute__((weak_import));
extern uint64_t IOHIDEventGetSenderID(GlyoIOHIDEventRef event) __attribute__((weak_import));

/// Registry ID of the HID event service that produced `event`, or 0 if unknown.
static inline uint64_t glyo_event_sender_id(CGEventRef event) {
    if (CGEventCopyIOHIDEvent == NULL || IOHIDEventGetSenderID == NULL || event == NULL) return 0;
    GlyoIOHIDEventRef hidEvent = CGEventCopyIOHIDEvent(event);
    if (hidEvent == NULL) return 0;
    uint64_t sender = IOHIDEventGetSenderID(hidEvent);
    CFRelease((CFTypeRef)hidEvent);
    return sender;
}

#endif
