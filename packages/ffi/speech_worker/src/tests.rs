use super::*;
use std::sync::mpsc::{channel, Sender};
use std::time::Duration;

const TIMEOUT: Duration = Duration::from_secs(3);

enum Request {
    Echo(u8),
    Flood,
    Fail,
    Panic,
}

struct Fake {
    processed: Sender<bool>,
}

impl Model<Request, u8> for Fake {
    fn process(&mut self, request: Request, reset: bool, output: &Output<u8>) -> Result<()> {
        match request {
            Request::Echo(value) => {
                assert!(output.push(Ok(value)));
                self.processed.send(reset).unwrap();
            }
            Request::Flood => {
                for _ in 0..OUTPUT_CAPACITY {
                    assert!(output.push(Ok(0)));
                }
                self.processed.send(reset).unwrap();
                assert!(!output.push(Ok(0)));
                assert!(output.is_cancelled());
            }
            Request::Fail => return Err(c"model error".to_owned()),
            Request::Panic => panic!("model panic"),
        }
        Ok(())
    }
}

fn start() -> (Worker<Request, u8>, Receiver<bool>) {
    let (processed, expected) = channel();
    let (worker, rate) = Worker::start("test", 1, move || Ok((Fake { processed }, 48000))).unwrap();
    assert_eq!(rate, 48000);
    (worker, expected)
}

#[test]
fn cancel_discards_both_queues_and_releases_a_blocked_producer() {
    let (worker, expected) = start();
    assert!(worker.submit(Request::Flood));
    assert!(expected.recv_timeout(TIMEOUT).unwrap());
    assert!(worker.submit(Request::Echo(1)));
    assert!(!worker.submit(Request::Echo(2)));
    assert_eq!(worker.pending(), 1);
    worker.cancel();
    assert_eq!(worker.pending(), 0);
    assert!(worker.next().is_none());
    assert!(worker.submit(Request::Echo(64)));
    assert!(expected.recv_timeout(TIMEOUT).unwrap());
    assert_eq!(worker.next(), Some(Ok(64)));
    assert!(worker.next().is_none());
    assert!(worker.submit(Request::Echo(32)));
    assert!(!expected.recv_timeout(TIMEOUT).unwrap());
    assert_eq!(worker.next(), Some(Ok(32)));
}

#[test]
fn shutdown_joins_a_producer_even_when_it_is_backpressured() {
    let (worker, expected) = start();
    assert!(worker.submit(Request::Flood));
    expected.recv_timeout(TIMEOUT).unwrap();
    drop(worker);
    assert!(expected.recv().is_err());
}

#[test]
fn processing_errors_are_reported_and_the_next_request_resets() {
    let (processed, expected) = channel();
    let (worker, _) = Worker::start("test", 3, move || Ok((Fake { processed }, 0))).unwrap();
    assert!(worker.submit(Request::Echo(1)));
    assert!(worker.submit(Request::Fail));
    assert!(worker.submit(Request::Echo(2)));
    assert!(expected.recv_timeout(TIMEOUT).unwrap());
    assert!(expected.recv_timeout(TIMEOUT).unwrap());
    assert_eq!(worker.next(), Some(Ok(1)));
    assert_eq!(worker.next(), Some(Err(c"model error".to_owned())));
    assert_eq!(worker.next(), Some(Ok(2)));
}

#[test]
fn startup_returns_the_original_failure() {
    let result = Worker::start::<Fake>("test", 1, || Err(c"missing model".to_owned()));
    assert_eq!(result.err().unwrap(), c"missing model");
}

#[test]
fn startup_panics_return_a_load_failure() {
    let result = Worker::start::<Fake>("test", 1, || panic!("model construction failed"));
    assert_eq!(
        result.err().unwrap(),
        c"Speech worker stopped before loading"
    );
}

#[test]
fn a_worker_panic_fails_once_without_reopening_the_queue_on_cancel() {
    let (mut worker, _) = start();
    assert!(worker.submit(Request::Panic));
    worker.handle.take().unwrap().join().unwrap();
    worker.cancel();
    assert_eq!(worker.pending(), 0);
    assert!(!worker.submit(Request::Echo(1)));
    assert_eq!(
        worker.next(),
        Some(Err(c"Speech worker stopped unexpectedly".to_owned()))
    );
    assert!(worker.next().is_none());
}

#[test]
fn invalid_worker_configuration_fails_before_model_construction() {
    for (name, capacity) in [("bad\0name", 1), ("test", 0)] {
        let result = Worker::start::<Fake>(name, capacity, || panic!("must not load"));
        assert_eq!(
            result.err().unwrap(),
            c"Invalid speech worker configuration"
        );
    }
}
