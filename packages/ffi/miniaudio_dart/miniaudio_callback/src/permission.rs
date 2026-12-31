//! Read microphone authorization on the owning thread without prompting.

#[cfg(target_os = "macos")]
mod macos {
    use std::ffi::{c_char, c_void};

    #[link(name = "AVFoundation", kind = "framework")]
    unsafe extern "C" {
        static AVMediaTypeAudio: *const c_void;
    }

    #[link(name = "objc")]
    unsafe extern "C" {
        fn objc_getClass(name: *const c_char) -> *mut c_void;
        fn sel_registerName(name: *const c_char) -> *const c_void;

        // +authorizationStatusForMediaType: takes one NSString and returns NSInteger.
        fn objc_msgSend(
            class: *mut c_void,
            selector: *const c_void,
            media_type: *const c_void,
        ) -> isize;
    }

    pub fn microphone_blocked() -> bool {
        unsafe {
            let class = objc_getClass(c"AVCaptureDevice".as_ptr());
            let selector = sel_registerName(c"authorizationStatusForMediaType:".as_ptr());
            if class.is_null() || selector.is_null() || AVMediaTypeAudio.is_null() {
                return false;
            }
            super::blocked(objc_msgSend(class, selector, AVMediaTypeAudio))
        }
    }
}

#[cfg(any(target_os = "macos", test))]
fn blocked(status: isize) -> bool {
    const RESTRICTED: isize = 1;
    const DENIED: isize = 2;
    matches!(status, RESTRICTED | DENIED)
}

#[no_mangle]
pub extern "C" fn bestie_ma_microphone_blocked() -> bool {
    #[cfg(target_os = "macos")]
    {
        macos::microphone_blocked()
    }
    #[cfg(not(target_os = "macos"))]
    {
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_restricted_and_denied_block_capture() {
        assert!(!blocked(0));
        assert!(blocked(1));
        assert!(blocked(2));
        assert!(!blocked(3));
        assert!(!blocked(4));
    }

    #[cfg(not(target_os = "macos"))]
    #[test]
    fn other_platforms_defer_to_the_audio_device() {
        assert!(!bestie_ma_microphone_blocked());
    }
}
