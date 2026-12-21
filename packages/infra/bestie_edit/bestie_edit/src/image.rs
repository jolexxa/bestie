use std::fs::OpenOptions;
use std::io::{ErrorKind, Read, Write};

const LIMIT: u64 = 16 * 1024 * 1024;

#[derive(Debug, PartialEq, Eq)]
pub enum Failure {
    Missing = 10,
    Denied = 11,
    NonRegular = 12,
    TooLarge = 13,
    Io = 14,
}

impl From<std::io::Error> for Failure {
    fn from(error: std::io::Error) -> Self {
        match error.kind() {
            ErrorKind::NotFound => Self::Missing,
            ErrorKind::PermissionDenied => Self::Denied,
            _ => Self::Io,
        }
    }
}

pub fn read(path: &str, mut out: impl Write) -> Result<(), Failure> {
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NONBLOCK | libc::O_NOFOLLOW | libc::O_NOCTTY);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x00200000;
        options.custom_flags(FILE_FLAG_OPEN_REPARSE_POINT);
    }
    let file = options.open(path)?;
    let metadata = file.metadata()?;
    if !metadata.is_file() {
        return Err(Failure::NonRegular);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
        if metadata.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
            return Err(Failure::NonRegular);
        }
    }
    if metadata.len() > LIMIT {
        return Err(Failure::TooLarge);
    }
    // The byte stream on stdout stays unframed. Only the size goes to stderr.
    writeln!(std::io::stderr(), "size {}", metadata.len())?;
    let mut bounded = file.take(LIMIT);
    std::io::copy(&mut bounded, &mut out)?;
    if bounded.into_inner().read(&mut [0])? != 0 {
        return Err(Failure::TooLarge);
    }
    out.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::{ScratchDir, ScratchFile};

    #[test]
    fn passes_exact_bytes_and_refuses_oversize_and_missing_files() {
        let file = ScratchFile::with(&[0, 255, 128]);
        let mut bytes = Vec::new();
        read(&file.path(), &mut bytes).unwrap();
        assert_eq!(bytes, [0, 255, 128]);
        let handle = OpenOptions::new().write(true).open(&file.0).unwrap();
        handle.set_len(LIMIT).unwrap();
        read(&file.path(), std::io::sink()).unwrap();
        handle.set_len(LIMIT + 1).unwrap();
        assert_eq!(read(&file.path(), std::io::sink()), Err(Failure::TooLarge));
        assert_eq!(
            read(&ScratchDir::new().join("missing"), std::io::sink()),
            Err(Failure::Missing)
        );
    }

    #[test]
    #[cfg(unix)]
    fn rejects_special_files_and_links() {
        let dir = ScratchDir::new();
        let link = dir.join("link");
        std::os::unix::fs::symlink("/dev/null", &link).unwrap();
        assert!(read(&link, std::io::sink()).is_err());
        assert_eq!(read("/dev/null", std::io::sink()), Err(Failure::NonRegular));
        let fifo = dir.join("fifo");
        assert!(std::process::Command::new("mkfifo")
            .arg(&fifo)
            .status()
            .unwrap()
            .success());
        assert_eq!(read(&fifo, std::io::sink()), Err(Failure::NonRegular));
    }
}
