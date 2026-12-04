//! Who writes the memory values that lists wait for, and what became of the waits nothing met.
//!
//! A queue stands at a wait for a memory value until the value is there; at a present the oldest wait goes on
//! whether it was met or not (`crate::queue`, `LEONIDA_WAIT_FORCE`). A wait that was passed that way lets the
//! lists behind it read what was not written yet. This book counts those, by the address waited at, and says
//! for each what is known of its writers: no write seen at that address at all, a write seen whose value does
//! not meet the wait, or a write by a method the project does not model (so that it never reached memory) whose
//! value would have met it. Only addresses, ranks and counters are kept: nothing of the title's data.
//!
//! The line it logs is cumulative, at most one in 10 s and 30 in a run; the last one of a run is its summary.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::ValueWait;

/// The list methods that write a value to memory, by their rank in a newer list's table.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Producer {
    /// Rank 71, `(address, value, flush, flags)`.
    BottomOfPipe32,
    /// Rank 72.
    BottomOfPipe64,
    /// Rank 90, `(address, value, flags)`.
    TopOfPipe32,
    /// Rank 91.
    TopOfPipe64,
    /// Rank 92, `(address, value, stage)`.
    BottomOfShader32,
    /// Rank 137, `(address, value, sync, control, flags)`.
    BottomOfPipe2X32,
    /// Rank 138.
    BottomOfPipe2X64,
}

impl Producer {
    /// The rank, for the log.
    pub(crate) const fn rank(self) -> u32 {
        match self {
            Producer::BottomOfPipe32 => 71,
            Producer::BottomOfPipe64 => 72,
            Producer::TopOfPipe32 => 90,
            Producer::TopOfPipe64 => 91,
            Producer::BottomOfShader32 => 92,
            Producer::BottomOfPipe2X32 => 137,
            Producer::BottomOfPipe2X64 => 138,
        }
    }

    /// Whether the write reaches memory: the first two always did, the others when `extended`
    /// (the project models them).
    const fn modelled(self, extended: bool) -> bool {
        matches!(self, Producer::BottomOfPipe32 | Producer::BottomOfPipe64) || extended
    }
}

/// What is known of a wait that was passed unmet.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Cause {
    /// No write by any list method was seen at the address (the CPU, a fence, another process or a
    /// method not known at all).
    NoWrite,
    /// A write was seen and its value does not meet the wait.
    ValueDiffers,
    /// The last write seen there is by a method that is not modelled, and its value meets the wait.
    UnmodelledWouldMeet,
    /// The last write seen there is by a method that is not modelled, and its value does not meet it.
    UnmodelledDiffers,
}

const CAUSES: [Cause; 4] =
    [Cause::NoWrite, Cause::ValueDiffers, Cause::UnmodelledWouldMeet, Cause::UnmodelledDiffers];

/// The cause of `wait` having been passed with `last` (writer and value) the last thing seen written
/// at its address.
pub(crate) fn classify(wait: &ValueWait, last: Option<(Producer, u64)>, extended: bool) -> Cause {
    match last {
        None => Cause::NoWrite,
        Some((who, _)) if who.modelled(extended) => Cause::ValueDiffers,
        Some((_, value)) if wait.holds_for(value) => Cause::UnmodelledWouldMeet,
        Some(_) => Cause::UnmodelledDiffers,
    }
}

/// Waits passed unmet at one address.
#[derive(Clone, Copy, Default)]
struct Opened {
    count: u64,
    cause: [u64; 4],
    /// The rank of the last method seen writing there (0: none).
    rank: u32,
}

/// Writes remembered, addresses with a wait passed, at most: past that they are counted together.
const WRITES: usize = 8192;
const ADDRESSES: usize = 64;
const EVERY: Duration = Duration::from_secs(10);
const LINES: u32 = 30;

#[derive(Default)]
pub(crate) struct Book {
    last: HashMap<u64, (Producer, u64)>,
    opened: HashMap<u64, Opened>,
    total: [u64; 4],
    /// Passed waits at addresses past the [`ADDRESSES`] kept.
    spilled: u64,
    lines: u32,
    last_line: Option<Instant>,
}

impl Book {
    /// `who` wrote `value` at `address` (as far as the list says; it lands when the list has run).
    pub(crate) fn wrote(&mut self, who: Producer, address: u64, value: u64) {
        if self.last.len() < WRITES || self.last.contains_key(&address) {
            self.last.insert(address, (who, value));
        }
    }

    /// `wait` was passed without being met.
    pub(crate) fn passed(&mut self, wait: &ValueWait, extended: bool) -> Cause {
        let last = self.last.get(&wait.address).copied();
        let cause = classify(wait, last, extended);
        let at = CAUSES.iter().position(|&c| c == cause).unwrap_or(0);
        self.total[at] += 1;
        if self.opened.len() < ADDRESSES || self.opened.contains_key(&wait.address) {
            let entry = self.opened.entry(wait.address).or_default();
            entry.count += 1;
            entry.cause[at] += 1;
            entry.rank = last.map_or(0, |(who, _)| who.rank());
        } else {
            self.spilled += 1;
        }
        cause
    }

    /// The cumulative line, when one is due at `now`.
    pub(crate) fn line(&mut self, now: Instant) -> Option<String> {
        if self.lines >= LINES || self.last_line.is_some_and(|at| now.duration_since(at) < EVERY) {
            return None;
        }
        self.lines += 1;
        self.last_line = Some(now);
        Some(self.summary())
    }

    /// Totals by cause and the four addresses passed most.
    pub(crate) fn summary(&self) -> String {
        let [none, differs, would, other] = self.total;
        let mut top: Vec<(&u64, &Opened)> = self.opened.iter().collect();
        top.sort_by(|a, b| b.1.count.cmp(&a.1.count).then(a.0.cmp(b.0)));
        let top: Vec<String> = top
            .iter()
            .take(4)
            .map(|(address, o)| {
                format!("{address:#x} x{} (writer rank {}; none/differs/would meet/other {:?})", o.count, o.rank, o.cause)
            })
            .collect();
        format!(
            "memory-value waits passed without being met, since the start: {} (no write seen {none}, write seen \
             that does not meet {differs}, unmodelled writer's value would meet {would}, unmodelled writer's value \
             does not {other}; addresses past the {ADDRESSES} kept {}); most passed: {}",
            none + differs + would + other,
            self.spilled,
            top.join(", ")
        )
    }
}

fn book() -> &'static Mutex<Book> {
    static BOOK: OnceLock<Mutex<Book>> = OnceLock::new();
    BOOK.get_or_init(|| Mutex::new(Book::default()))
}

/// Whether the methods of ranks 90 to 92, 137 and 138 write their values.
pub(crate) fn extended() -> bool {
    false
}

/// A list method wrote `value` at `address`.
pub(crate) fn wrote(who: Producer, address: u64, value: u64) {
    if address != 0 {
        book().lock().unwrap_or_else(|e| e.into_inner()).wrote(who, address, value);
    }
}

/// A queue passed `wait` at a present without its value being there.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn passed(wait: &ValueWait) {
    let line = {
        let mut book = book().lock().unwrap_or_else(|e| e.into_inner());
        book.passed(wait, extended());
        book.line(Instant::now())
    };
    if let Some(line) = line {
        tracing::info!("{line}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn wait(address: u64, comparison: u32, reference: u64) -> ValueWait {
        ValueWait { address, comparison, reference, wide: true }
    }

    /// A wait with no write seen at its address is `NoWrite`; one whose last write is by a method that does
    /// not reach memory says whether the value written would have met it.
    #[test]
    fn a_passed_wait_is_told_by_its_writer() {
        let w = wait(0x1000, 7, 5);
        assert_eq!(classify(&w, None, false), Cause::NoWrite);
        assert_eq!(classify(&w, Some((Producer::BottomOfPipe64, 1)), false), Cause::ValueDiffers);
        assert_eq!(classify(&w, Some((Producer::TopOfPipe64, 9)), false), Cause::UnmodelledWouldMeet);
        assert_eq!(classify(&w, Some((Producer::TopOfPipe64, 4)), false), Cause::UnmodelledDiffers);
        // Modelled, the same writer is an ordinary one.
        assert_eq!(classify(&w, Some((Producer::TopOfPipe64, 9)), true), Cause::ValueDiffers);
    }

    #[test]
    fn the_book_counts_by_address_and_cause() {
        let mut book = Book::default();
        book.wrote(Producer::BottomOfShader32, 0x2000, 3);
        book.wrote(Producer::BottomOfPipe32, 0x3000, 0);
        let w = |address| wait(address, 7, 3);
        assert_eq!(book.passed(&w(0x2000), false), Cause::UnmodelledWouldMeet);
        assert_eq!(book.passed(&w(0x2000), false), Cause::UnmodelledWouldMeet);
        assert_eq!(book.passed(&w(0x3000), false), Cause::ValueDiffers);
        assert_eq!(book.passed(&w(0x4000), false), Cause::NoWrite);
        assert_eq!(book.total, [1, 1, 2, 0]);
        let summary = book.summary();
        assert!(summary.contains("since the start: 4"), "{summary}");
        assert!(summary.contains("0x2000 x2 (writer rank 92"), "{summary}");
    }

    #[test]
    fn the_line_is_rate_limited() {
        let mut book = Book::default();
        let start = Instant::now();
        assert!(book.line(start).is_some());
        assert!(book.line(start + Duration::from_secs(9)).is_none());
        assert!(book.line(start + Duration::from_secs(10)).is_some());
        let mut at = start + Duration::from_secs(10);
        let mut lines = 2;
        for _ in 0..100 {
            at += EVERY;
            lines += u32::from(book.line(at).is_some());
        }
        assert_eq!(lines, LINES);
    }

    #[test]
    fn the_book_is_bounded() {
        let mut book = Book::default();
        for i in 0..(ADDRESSES as u64 + 5) {
            book.passed(&wait(0x1000 + i * 8, 7, 1), false);
        }
        assert_eq!(book.opened.len(), ADDRESSES);
        assert_eq!(book.spilled, 5);
    }
}
