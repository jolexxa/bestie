//! Thread-owned model inference with bounded input and output.
//! Cancelling a stream frees both queues, even during a model call.

use std::collections::VecDeque;
use std::ffi::CString;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{
    atomic::{AtomicBool, Ordering},
    mpsc::{sync_channel, Receiver, SyncSender},
    Arc, Condvar, Mutex,
};
use std::thread::{self, JoinHandle};

pub type Result<T> = std::result::Result<T, CString>;

pub trait Model<I, O> {
    /// Reset on the first request, after cancellation, or after a failed request.
    fn process(&mut self, input: I, reset: bool, output: &Output<O>) -> Result<()>;
}

pub struct Output<T> {
    cancelled: AtomicBool,
    tx: SyncSender<Result<T>>,
}

impl<T> Output<T> {
    /// Check before copying borrowed model output.
    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Acquire)
    }

    /// Wait for space on the model thread. Cancelling disconnects the receiver.
    pub fn push(&self, data: Result<T>) -> bool {
        !self.is_cancelled() && self.tx.send(data).is_ok()
    }
}

const OUTPUT_CAPACITY: usize = 32;

struct Stream<I, O> {
    inputs: VecDeque<I>,
    output: Arc<Output<O>>,
    results: Receiver<Result<O>>,
}

impl<I, O> Stream<I, O> {
    fn new() -> Self {
        let (tx, results) = sync_channel(OUTPUT_CAPACITY);
        Self {
            inputs: VecDeque::new(),
            output: Arc::new(Output {
                cancelled: AtomicBool::new(false),
                tx,
            }),
            results,
        }
    }
}

impl<I, O> Drop for Stream<I, O> {
    fn drop(&mut self) {
        self.output.cancelled.store(true, Ordering::Release);
    }
}

enum State<I, O> {
    Running(Stream<I, O>),
    Failed,
    Closed,
}

struct Inbox<I, O> {
    state: Mutex<State<I, O>>,
    ready: Condvar,
}

impl<I, O> Inbox<I, O> {
    fn receive(&self) -> Option<(I, Arc<Output<O>>)> {
        let mut state = self.state.lock().unwrap();
        while let State::Running(stream) = &mut *state {
            if let Some(input) = stream.inputs.pop_front() {
                return Some((input, stream.output.clone()));
            }
            state = self.ready.wait(state).unwrap();
        }
        None
    }

    fn run(&self, mut model: impl Model<I, O>) {
        let mut previous = None;
        while let Some((input, output)) = self.receive() {
            if output.is_cancelled() {
                continue;
            }
            let reset = previous
                .as_ref()
                .is_none_or(|last| !Arc::ptr_eq(last, &output));
            match model.process(input, reset, &output) {
                Ok(()) => previous = Some(output),
                Err(error) => {
                    output.push(Err(error));
                    previous = None;
                }
            }
        }
    }
}

pub struct Worker<I, O> {
    inbox: Arc<Inbox<I, O>>,
    capacity: usize,
    handle: Option<JoinHandle<()>>,
}

impl<I: Send + 'static, O: Send + 'static> Worker<I, O> {
    /// The model is created, used and destroyed entirely on the worker thread.
    pub fn start<M: Model<I, O>>(
        name: &str,
        capacity: usize,
        load: impl FnOnce() -> Result<(M, i32)> + Send + 'static,
    ) -> Result<(Self, i32)> {
        if capacity == 0 || name.contains('\0') {
            return Err(c"Invalid speech worker configuration".to_owned());
        }
        let (ready, loaded) = sync_channel(1);
        let inbox = Arc::new(Inbox {
            state: Mutex::new(State::Running(Stream::new())),
            ready: Condvar::new(),
        });
        let worker = inbox.clone();
        let handle = thread::Builder::new()
            .name(name.into())
            .spawn(move || {
                let (model, rate) = match load() {
                    Ok(value) => value,
                    Err(error) => {
                        let _ = ready.send(Err(error));
                        return;
                    }
                };
                if ready.send(Ok(rate)).is_err() {
                    return;
                }
                // A panicked model must never process another request.
                if catch_unwind(AssertUnwindSafe(|| worker.run(model))).is_err() {
                    *worker.state.lock().unwrap() = State::Failed;
                }
            })
            .map_err(|_| c"Could not start speech worker".to_owned())?;
        let worker = Self {
            inbox,
            capacity,
            handle: Some(handle),
        };
        let rate = loaded
            .recv()
            .map_err(|_| c"Speech worker stopped before loading".to_owned())??;
        Ok((worker, rate))
    }

    /// Reject immediately if the input queue is full or the model has stopped.
    pub fn submit(&self, data: I) -> bool {
        let mut state = self.inbox.state.lock().unwrap();
        let State::Running(stream) = &mut *state else {
            return false;
        };
        if stream.inputs.len() >= self.capacity {
            return false;
        }
        stream.inputs.push_back(data);
        self.inbox.ready.notify_one();
        true
    }

    /// Requests waiting to run, excluding the one currently being processed.
    pub fn pending(&self) -> usize {
        match &*self.inbox.state.lock().unwrap() {
            State::Running(stream) => stream.inputs.len(),
            _ => 0,
        }
    }

    pub fn next(&self) -> Option<Result<O>> {
        let mut state = self.inbox.state.lock().unwrap();
        match &*state {
            State::Running(stream) => stream.results.try_recv().ok(),
            State::Failed => {
                *state = State::Closed;
                Some(Err(c"Speech worker stopped unexpectedly".to_owned()))
            }
            State::Closed => None,
        }
    }

    pub fn cancel(&self) {
        let mut state = self.inbox.state.lock().unwrap();
        if let State::Running(stream) = &mut *state {
            *stream = Stream::new();
        }
    }
}

impl<I, O> Drop for Worker<I, O> {
    fn drop(&mut self) {
        *self.inbox.state.lock().unwrap() = State::Closed;
        self.inbox.ready.notify_one();
        if let Some(handle) = self.handle.take() {
            let _ = handle.join();
        }
    }
}

#[cfg(test)]
mod tests;
