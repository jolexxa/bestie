/// The decoder and codec run concurrently. Leave room for capture, echo
/// cancellation and the app. Extra decoder threads can slow down each step.
#[derive(Debug, PartialEq, Eq)]
pub struct SynthesisThreads {
    pub decoder: i32,
    pub codec: i32,
}

impl SynthesisThreads {
    pub fn new(available: usize) -> Self {
        let codec = if available >= 8 { 2 } else { 1 };
        let decoder = available.saturating_sub(codec + 1).clamp(1, 6);
        Self {
            decoder: decoder as i32,
            codec: codec as i32,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn both_stages_have_a_worker_even_on_one_core() {
        for available in 1..=3 {
            let threads = SynthesisThreads::new(available);
            assert_eq!(threads.decoder, 1);
            assert_eq!(threads.codec, 1);
        }
    }

    #[test]
    fn small_machines_share_the_available_budget() {
        let threads = SynthesisThreads::new(4);
        assert_eq!(threads.decoder, 2);
        assert_eq!(threads.codec, 1);
        let threads = SynthesisThreads::new(8);
        assert_eq!(threads.decoder, 5);
        assert_eq!(threads.codec, 2);
    }

    #[test]
    fn large_machines_leave_capacity_for_other_work() {
        for available in [10, 16, 64] {
            let threads = SynthesisThreads::new(available);
            assert_eq!(threads.decoder, 6);
            assert_eq!(threads.codec, 2);
        }
    }
}
