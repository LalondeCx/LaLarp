//! Two fixes to the retail build's 16-bit-indexed range allocator (its node
//! array at `+0x908F020`): a long session's hang, and its crash on a `-1`
//! link.
//!
//! - `+0xBC0380` (a slot's ensure-size entry) reads the slot's two sizes
//!   without the allocator's lock (`+0x76B8E70`, a recursive critical
//!   section taken by `+0x4B40` and given back by `+0x4D9DAB0`), then calls
//!   the free and alloc helpers, each of which locks around itself. Two
//!   workers on the same slot can both see it too small and both rebuild it,
//!   so a live node is written over: the lists close into a cycle (a worker
//!   walks it forever, no frame begins, and the title's watchdog ends the
//!   game ~30 s later) or keep a `-1` link (`0xc0000005` reading
//!   `0x4fffffffb`). The entry is detoured to run whole under that lock.
//! - `+0xAD52D0` (is a node free) returns false for the two sentinels, but
//!   `0xFFFF` is neither and passes. The `je` at `+0xAD52E2` becomes `jbe`,
//!   so every index from the first sentinel on is not free.
//!
//! From lobomfz/VIctory-xmem PR #466 (vMohammad24), which fixes its issues
//! #436 and #142; there a player reported hours of play without the crash
//! that came after 30 to 60 minutes. Same build, same offsets; the bytes
//! were checked against the image here. `LARP_RANGE_ALLOCATOR_FIX=0`
//! leaves the title as it is.

use std::sync::atomic::{AtomicUsize, Ordering};

/// The retail build's hash, as in `crate::hooks`.
const RETAIL_BUILD: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";

/// The slot ensure-size entry: `push rsi`, `push rdi`, `push rbp`,
/// `push rbx`, `sub rsp, 28h`. Its arguments are in rcx, edx and r8.
const ENSURE: usize = 0x0BC_0380;
const ENSURE_ENTRY: [u8; 8] = [0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28];
/// The allocator's lock and the title's functions that take and give it
/// (the same two as the stream pager's lock, `larp_game::hooks`).
const LOCK: usize = 0x76B_8E70;
const LOCK_FN: usize = 0x4B40;
const UNLOCK_FN: usize = 0x4D9_DAB0;
/// `je` over `cmp [first sentinel], cx` in the is-free check, and the `jbe`
/// put in its place (same target).
const IS_FREE_JUMP: usize = 0x0AD_52E2;
const STOCK_JUMP: [u8; 2] = [0x74, 0x0A];
const FIXED_JUMP: [u8; 2] = [0x76, 0x0A];

static BASE: AtomicUsize = AtomicUsize::new(0);
static ENSURE_ORIGINAL: AtomicUsize = AtomicUsize::new(0);

/// The ensure-size entry, run whole under the allocator's lock. The lock is
/// recursive, so the helpers it calls take it again as they always did.
extern "system" fn ensure_locked(allocator: u64, size: u64, slot: u64) -> u64 {
    let base = BASE.load(Ordering::Relaxed);
    // SAFETY: set before the detour went in, to the title's own functions
    // (both take the lock's address) and the original entry (same
    // signature as this one).
    unsafe {
        let lock: extern "system" fn(usize) = std::mem::transmute(base + LOCK_FN);
        let unlock: extern "system" fn(usize) = std::mem::transmute(base + UNLOCK_FN);
        let original: extern "system" fn(u64, u64, u64) -> u64 =
            std::mem::transmute(ENSURE_ORIGINAL.load(Ordering::Relaxed));
        lock(base + LOCK);
        let r = original(allocator, size, slot);
        unlock(base + LOCK);
        r
    }
}

/// Places both fixes in the image at `base` if it is the retail build.
/// Call before the title runs.
pub fn install(blake3_hex: &str, base: usize) {
    if blake3_hex != RETAIL_BUILD {
        return;
    }
    if std::env::var_os("LARP_RANGE_ALLOCATOR_FIX").is_some_and(|v| v == "0") {
        tracing::info!("hook: range allocator left as it is (LARP_RANGE_ALLOCATOR_FIX=0)");
        return;
    }
    BASE.store(base, Ordering::Relaxed);
    // SAFETY: the retail build (its hash), mapped at `base`, and no title
    // code runs yet; the detour and the patch compare the stock bytes
    // before they write, and leave the code as it was on an error.
    let ensure = unsafe {
        larp_loader::detour(
            base + ENSURE,
            &ENSURE_ENTRY,
            &[],
            ensure_locked as *const () as usize,
            &ENSURE_ORIGINAL,
        )
    };
    match ensure {
        Ok(()) => tracing::info!("hook: range allocator slot resize runs under its lock"),
        Err(e) => tracing::warn!("hook: range allocator slot resize not placed: {e}"),
    }
    // SAFETY: as above.
    match unsafe { larp_loader::patch(base + IS_FREE_JUMP, &STOCK_JUMP, &FIXED_JUMP) } {
        Ok(()) => tracing::info!("hook: range allocator takes no index past its sentinels as free"),
        Err(e) => tracing::warn!("hook: range allocator free check not patched: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn free_check_only_turns_je_into_jbe() {
        assert_eq!(STOCK_JUMP[1], FIXED_JUMP[1]);
        assert_eq!((STOCK_JUMP[0], FIXED_JUMP[0]), (0x74, 0x76));
    }
}
