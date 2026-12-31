use std::ffi::CString;
use std::sync::{
    atomic::{
        AtomicU64, AtomicUsize,
        Ordering::{AcqRel, Acquire},
    },
    mpsc::{sync_channel, Receiver, SyncSender, TrySendError},
    Arc,
};
use std::thread::{self, JoinHandle};
use std::time::Duration;

pub type Result<T> = std::result::Result<T, CString>;

struct Item<T> {
    epoch: u64,
    data: T,
}

pub struct Output<T> {
    epoch: u64,
    current: Arc<AtomicU64>,
    tx: SyncSender<Item<Result<T>>>,
}

impl<T> Output<T> {
    // Only on a model worker. Cancellation must also release a producer
    // waiting on a full queue when the consumer has stopped reading.
    pub fn push(&self, data: Result<T>) -> bool {
        let mut item = Item {
            epoch: self.epoch,
            data,
        };
        while self.epoch == self.current.load(Acquire) {
            match self.tx.try_send(item) {
                Ok(()) => return true,
                Err(TrySendError::Disconnected(_)) => return false,
                Err(TrySendError::Full(pending)) => {
                    item = pending;
                    thread::park_timeout(Duration::from_millis(2));
                }
            }
        }
        false
    }
}

pub struct Worker<I, O> {
    tx: Option<SyncSender<Item<I>>>,
    rx: Receiver<Item<Result<O>>>,
    queued: Arc<AtomicUsize>,
    epoch: Arc<AtomicU64>,
    handle: Option<JoinHandle<()>>,
}

pub trait Model<I, O> {
    fn process(&mut self, input: I, reset: bool, output: &Output<O>) -> Result<()>;
}

impl<I: Send + 'static, O: Send + 'static> Worker<I, O> {
    pub fn start<M: Model<I, O>>(
        name: &str,
        capacity: usize,
        load: impl FnOnce() -> Result<(M, i32)> + Send + 'static,
    ) -> Result<(Self, i32)> {
        let (input, requests) = sync_channel::<Item<I>>(capacity);
        let (tx, rx) = sync_channel(32);
        let (ready, loaded) = sync_channel(1);
        let current = Arc::new(AtomicU64::new(1));
        let epoch = current.clone();
        let queued = Arc::new(AtomicUsize::new(0));
        let pending = queued.clone();
        let handle = thread::Builder::new()
            .name(name.into())
            .spawn(move || {
                let (mut model, rate) = match load() {
                    Ok(value) => value,
                    Err(error) => {
                        let _ = ready.send(Err(error));
                        return;
                    }
                };
                if ready.send(Ok(rate)).is_err() {
                    return;
                }
                let mut previous = 0;
                for request in requests {
                    pending.fetch_sub(1, AcqRel);
                    if request.epoch != current.load(Acquire) {
                        continue;
                    }
                    let output = Output {
                        epoch: request.epoch,
                        current: current.clone(),
                        tx: tx.clone(),
                    };
                    let result = model.process(request.data, request.epoch != previous, &output);
                    previous = request.epoch;
                    if let Err(error) = result {
                        output.push(Err(error));
                        previous = 0;
                    }
                }
            })
            .map_err(|_| c"Could not start speech worker".to_owned())?;
        let worker = Self {
            tx: Some(input),
            queued,
            rx,
            epoch,
            handle: Some(handle),
        };
        let rate = loaded
            .recv()
            .map_err(|_| c"Speech worker stopped before loading".to_owned())??;
        Ok((worker, rate))
    }

    pub fn submit(&self, data: I) -> bool {
        let epoch = self.epoch.load(Acquire);
        self.queued.fetch_add(1, AcqRel);
        let accepted = self
            .tx
            .as_ref()
            .is_some_and(|sender| sender.try_send(Item { epoch, data }).is_ok());
        if !accepted {
            self.queued.fetch_sub(1, AcqRel);
        }
        accepted
    }

    pub fn pending(&self) -> usize {
        self.queued.load(Acquire)
    }

    pub fn next(&self) -> Option<Result<O>> {
        let epoch = self.epoch.load(Acquire);
        self.rx
            .try_iter()
            .find(|item| item.epoch == epoch)
            .map(|item| item.data)
    }

    pub fn cancel(&self) {
        self.epoch.fetch_add(1, AcqRel);
        while self.rx.try_recv().is_ok() {}
    }
}

impl<I, O> Drop for Worker<I, O> {
    fn drop(&mut self) {
        self.epoch.fetch_add(1, AcqRel);
        self.tx.take();
        if let Some(handle) = self.handle.take() {
            let _ = handle.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pcm::receive;
    use std::sync::mpsc::Sender;

    struct Fake {
        produced: Sender<bool>,
    }

    impl Model<u8, Vec<f32>> for Fake {
        fn process(&mut self, value: u8, reset: bool, output: &Output<Vec<f32>>) -> Result<()> {
            let mut bytes = [0, value];
            let data = std::ptr::from_ref(output).cast_mut().cast();
            assert!(unsafe { receive(bytes.as_ptr(), 2, data) });
            bytes.fill(0);
            self.produced.send(reset).unwrap();
            if value == 1 {
                for _ in 0..40 {
                    if !output.push(Ok(vec![])) {
                        break;
                    }
                }
            }
            Ok(())
        }
    }

    #[test]
    fn cancellation_invalidates_old_audio_and_resets_the_worker() {
        let (produced, expected) = std::sync::mpsc::channel();
        let (worker, _) = Worker::start("test", 2, move || Ok((Fake { produced }, 48000))).unwrap();
        assert!(worker.submit(1));
        assert!(expected.recv().unwrap());
        worker.cancel();
        assert!(worker.submit(64));
        assert!(expected.recv_timeout(Duration::from_secs(3)).unwrap());
        assert_eq!(worker.next().unwrap().unwrap(), vec![0.5]);
        assert!(worker.next().is_none());
        assert_eq!(worker.pending(), 0);
        assert!(worker.submit(32));
        assert!(!expected.recv().unwrap());
        assert_eq!(worker.next().unwrap().unwrap(), vec![0.25]);
    }

    #[test]
    fn shutdown_joins_a_producer_even_when_it_is_backpressured() {
        let (produced, expected) = std::sync::mpsc::channel();
        let (worker, _) = Worker::start("test", 1, move || Ok((Fake { produced }, 0))).unwrap();
        assert!(worker.submit(1));
        expected.recv().unwrap();
        drop(worker);
        assert!(expected.recv().is_err());
    }

    #[test]
    fn startup_returns_the_original_failure() {
        let result = Worker::start::<Fake>("test", 1, || Err(c"missing model".to_owned()));
        assert_eq!(result.err().unwrap(), c"missing model");
    }
}
