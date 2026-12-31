//! A token transfers one producer connection without exposing a device address.
use super::audio::Duplex;
use std::collections::HashMap;
use std::sync::{
    atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering},
    Arc, LazyLock, Mutex,
};

static PENDING: LazyLock<Mutex<HashMap<u64, Arc<Endpoint>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));
static NEXT: AtomicU64 = AtomicU64::new(1);

pub struct Endpoint {
    pub queues: Duplex,
    pub delay: AtomicU32,
    pub hands_free: AtomicBool,
    active: AtomicBool,
}

impl Endpoint {
    pub fn new(muted: bool) -> Self {
        Self {
            queues: Duplex::new(muted),
            delay: AtomicU32::new(0),
            hands_free: AtomicBool::new(true),
            active: AtomicBool::new(true),
        }
    }

    pub fn active(&self) -> bool {
        self.active.load(Ordering::Acquire)
    }

    pub fn revoke(&self) {
        self.active.store(false, Ordering::Release);
    }
}

/// Dropping an unclaimed registration retires its token as well.
pub struct Registration(pub u64);
impl Registration {
    pub fn publish(endpoint: Arc<Endpoint>) -> Self {
        let token = NEXT.fetch_add(1, Ordering::Relaxed);
        PENDING.lock().unwrap().insert(token, endpoint);
        Self(token)
    }

    pub fn claim(token: u64) -> Option<Arc<Endpoint>> {
        PENDING
            .lock()
            .unwrap()
            .remove(&token)
            .filter(|endpoint| endpoint.active())
    }
}
impl Drop for Registration {
    fn drop(&mut self) {
        PENDING.lock().unwrap().remove(&self.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn claims_are_single_use_and_outlive_revocation_safely() {
        let endpoint = Arc::new(Endpoint::new(true));
        let registration = Registration::publish(endpoint.clone());
        let token = registration.0;
        let peer = std::thread::spawn(move || Registration::claim(token).unwrap())
            .join()
            .unwrap();
        assert!(Registration::claim(token).is_none());
        assert!(peer.active());
        assert_eq!(peer.delay.load(Ordering::Relaxed), 0);
        assert!(peer.hands_free.load(Ordering::Relaxed));
        peer.queues.write(&[0.5]);
        assert_eq!(endpoint.queues.levels().queued, 1);
        endpoint.revoke();
        drop(registration);
        drop(endpoint);
        assert!(!peer.active());
    }

    #[test]
    fn abandoning_a_connection_invalidates_its_token() {
        let endpoint = Arc::new(Endpoint::new(true));
        let registration = Registration::publish(endpoint.clone());
        let token = registration.0;
        drop(registration);
        assert!(Registration::claim(token).is_none());
        let other = Registration::publish(endpoint.clone());
        endpoint.revoke();
        assert!(Registration::claim(other.0).is_none());
    }
}
