//! One writer at a time per path: a lock file beside the target, held for the
//! whole mutation, so parallel edits of one file wait their turn instead of
//! overwriting each other.

use std::fs::{self, File, OpenOptions};
use std::io;
use std::path::{Path, PathBuf};

use same_file::Handle;

use crate::disk::sibling;

const SUFFIX: &str = ".bestie-edit.lock";

/// An exclusive hold on a path's lock. Dropping it removes the lock file and
/// releases the lock, in that order.
pub struct PathLock {
    file: File,
    path: PathBuf,
}

/// Takes the lock beside `target`, waiting for any current holder to finish.
pub fn hold(target: &Path) -> io::Result<PathLock> {
    let path = sibling(target, SUFFIX);
    loop {
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(&path)?;
        file.lock()?;
        // The holder that just released may have removed the file we opened,
        // in which case the name now belongs to a newer file whose lock we do
        // not hold, and we go again.
        let held = Handle::from_file(file.try_clone()?)?;
        if Handle::from_path(&path).is_ok_and(|current| current == held) {
            return Ok(PathLock { file, path });
        }
    }
}

impl Drop for PathLock {
    fn drop(&mut self) {
        #[cfg(not(windows))]
        let _ = fs::remove_file(&self.path);
        #[cfg(windows)]
        retire(&self.path);
        let _ = self.file.unlock();
    }
}

// Windows can deny opens while a name is pending deletion. Move the lock
// aside while we still own it so the next writer can open the original name.
#[cfg(windows)]
fn retire(path: &Path) {
    use std::sync::atomic::{AtomicUsize, Ordering};

    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let retired = path.with_file_name(format!(".bestie-edit-{}-{id}.retired", std::process::id()));
    retire_to(path, &retired);
}

#[cfg(windows)]
fn retire_to(path: &Path, retired: &Path) {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::MoveFileW;

    let wide = |value: &Path| {
        value
            .as_os_str()
            .encode_wide()
            .chain([0])
            .collect::<Vec<_>>()
    };
    let from = wide(path);
    let to = wide(retired);
    // MoveFileW refuses to overwrite an existing file. On failure leave
    // the lock in place for the next writer to reuse.
    // SAFETY: Both paths are NUL-terminated and live through the call.
    if unsafe { MoveFileW(from.as_ptr(), to.as_ptr()) } != 0 {
        let _ = fs::remove_file(retired);
    }
}

#[cfg(test)]
mod tests {
    use std::sync::mpsc;
    use std::sync::{Arc, Barrier, Mutex};
    use std::thread;
    use std::time::Duration;

    use super::*;
    use crate::scratch::{ScratchDir, ScratchFile};

    fn lock_path(file: &ScratchFile) -> PathBuf {
        sibling(&file.0, SUFFIX)
    }

    #[test]
    fn holding_makes_the_lock_file_and_releasing_removes_it() {
        let file = ScratchFile::with(b"x\n");
        let lock = hold(&file.0).unwrap();
        assert!(lock_path(&file).exists());
        drop(lock);
        assert!(!lock_path(&file).exists());
    }

    #[test]
    #[cfg(windows)]
    fn retiring_a_lock_never_overwrites_an_existing_file() {
        let dir = ScratchDir::new();
        let lock = dir.0.join("editor.lock");
        let existing = dir.0.join("existing.txt");
        fs::write(&lock, b"lock").unwrap();
        fs::write(&existing, b"keep").unwrap();
        retire_to(&lock, &existing);
        assert_eq!(fs::read(existing).unwrap(), b"keep");
        assert_eq!(fs::read(lock).unwrap(), b"lock");
    }

    #[test]
    fn different_files_in_one_directory_can_be_locked_together() {
        let dir = ScratchDir::new();
        let a = dir.0.join("a.txt");
        let b = dir.0.join("b.txt");
        let _first = hold(&a).unwrap();
        let _second = hold(&b).unwrap();
        assert!(sibling(&a, SUFFIX).exists());
        assert!(sibling(&b, SUFFIX).exists());
    }

    #[test]
    fn competing_writers_can_repeatedly_take_turns_without_a_denial() {
        let dir = ScratchDir::new();
        let target = dir.0.join("shared.txt");
        const WRITERS: usize = 4;
        let start = Barrier::new(WRITERS);
        let writer = Mutex::new(());
        thread::scope(|scope| {
            for _ in 0..WRITERS {
                scope.spawn(|| {
                    start.wait();
                    for _ in 0..32 {
                        let _lock = hold(&target).unwrap();
                        let _exclusive = writer.try_lock().expect("two writers held the lock");
                        thread::yield_now();
                    }
                });
            }
        });
        assert_eq!(fs::read_dir(&dir.0).unwrap().count(), 0);
    }

    #[test]
    fn a_second_holder_waits_for_the_first_to_release() {
        let file = ScratchFile::with(b"x\n");
        let log = Arc::new(Mutex::new(Vec::new()));
        let (waiting, is_waiting) = mpsc::channel();

        let first = hold(&file.0).unwrap();
        let second = thread::spawn({
            let path = file.0.clone();
            let log = Arc::clone(&log);
            move || {
                waiting.send(()).unwrap();
                let _held = hold(&path).unwrap();
                log.lock().unwrap().push("second held");
            }
        });
        is_waiting.recv().unwrap();
        thread::sleep(Duration::from_millis(50));
        log.lock().unwrap().push("first released");
        drop(first);
        second.join().unwrap();

        assert_eq!(*log.lock().unwrap(), ["first released", "second held"]);
        assert!(!lock_path(&file).exists());
    }

    #[test]
    fn a_lock_file_left_behind_is_reused_and_cleaned_up() {
        let file = ScratchFile::with(b"x\n");
        fs::write(lock_path(&file), b"from a crashed holder").unwrap();
        let lock = hold(&file.0).unwrap();
        assert!(lock_path(&file).exists());
        drop(lock);
        assert!(!lock_path(&file).exists());
    }
}
