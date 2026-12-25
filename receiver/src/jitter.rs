//! Fixed-capacity PCM ring buffer between the UDP thread and the audio callback.
//!
//! Playback starts once `prefill` samples are queued; underruns play silence
//! and are counted; overruns drop the oldest audio.

use std::collections::VecDeque;

#[derive(Debug)]
pub struct JitterBuffer {
    queue: VecDeque<i16>,
    capacity: usize,
    prefill: usize,
    primed: bool,
    pub underruns: u64,
    pub overruns: u64,
    last_seq: Option<u16>,
    pub lost: u64,
}

impl JitterBuffer {
    /// `prefill_ms` of audio before playback starts; capacity is 4× that.
    pub fn new(prefill_ms: u32, sample_rate: u32) -> JitterBuffer {
        let prefill = (sample_rate * prefill_ms / 1000) as usize;
        JitterBuffer {
            queue: VecDeque::with_capacity(prefill * 4),
            capacity: prefill * 4,
            prefill,
            primed: false,
            underruns: 0,
            overruns: 0,
            last_seq: None,
            lost: 0,
        }
    }

    pub fn push(&mut self, seq: u16, samples: &[i16]) {
        if let Some(last) = self.last_seq {
            let gap = seq.wrapping_sub(last);
            if gap > 1 && gap < 0x8000 {
                self.lost += (gap - 1) as u64;
            }
        }
        self.last_seq = Some(seq);
        for &s in samples {
            if self.queue.len() >= self.capacity {
                self.queue.pop_front();
                self.overruns += 1;
            }
            self.queue.push_back(s);
        }
        if self.queue.len() >= self.prefill {
            self.primed = true;
        }
    }

    /// Fills `out`; silence while priming or on underrun.
    pub fn pop(&mut self, out: &mut [i16]) {
        if !self.primed {
            out.fill(0);
            return;
        }
        for slot in out.iter_mut() {
            match self.queue.pop_front() {
                Some(s) => *slot = s,
                None => {
                    *slot = 0;
                    self.underruns += 1;
                    self.primed = false;
                }
            }
        }
    }

    pub fn queued(&self) -> usize {
        self.queue.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn primes_then_plays_then_underruns() {
        let mut jb = JitterBuffer::new(1, 1000); // prefill 1 sample for a tiny test
        let mut out = [9i16; 2];
        jb.pop(&mut out);
        assert_eq!(out, [0, 0]);
        jb.push(0, &[5, 6, 7]);
        jb.pop(&mut out);
        assert_eq!(out, [5, 6]);
        jb.pop(&mut out);
        assert_eq!(out, [7, 0]);
        assert_eq!(jb.underruns, 1);
    }

    #[test]
    fn counts_lost_packets_and_overruns() {
        let mut jb = JitterBuffer::new(2, 1000); // capacity 8
        jb.push(1, &[1, 2]);
        jb.push(4, &[3, 4]);
        assert_eq!(jb.lost, 2);
        jb.push(5, &[0; 10]);
        assert!(jb.overruns >= 6);
        assert_eq!(jb.queued(), 8);
        jb.push(65535, &[1]);
        jb.push(0, &[1]); // wraparound is not a loss
        assert_eq!(jb.lost, 2);
    }
}
