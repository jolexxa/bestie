//! Linux confinement is staged because a PID namespace only takes effect
//! for children of the process that creates it.
use crate::{backend, wire, ConfineError, Network, Policy};
use landlock::PathFd;
use std::{fs, io, path::Path};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Procfs {
    Private,
    Closed,
}

pub fn decode(program: &[u8]) -> Result<(Procfs, Policy), ConfineError> {
    let mut fields = program.split(|&b| b == 0);
    if fields.next() != Some(b"sandbox/2") {
        return Err(wire::WireError::BadMagic.into());
    }
    let mode = match fields.next() {
        Some(b"private") => Procfs::Private,
        Some(b"closed") => Procfs::Closed,
        _ => return Err(wire::WireError::BadMagic.into()),
    };
    Ok((mode, wire::parse_fields(fields)?))
}

fn checked(result: libc::c_int) -> io::Result<()> {
    if result < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

pub fn prepare(mode: Procfs, network: Network) -> io::Result<()> {
    let private = mode == Procfs::Private;
    let local = network == Network::Local;
    if !private && !local {
        return Ok(());
    }
    let mut flags = libc::CLONE_NEWUSER;
    if private {
        flags |= libc::CLONE_NEWNS | libc::CLONE_NEWPID;
    }
    if local {
        flags |= libc::CLONE_NEWNET;
    }
    let (uid, gid) = unsafe { (libc::getuid(), libc::getgid()) };
    checked(unsafe { libc::unshare(flags) })?;
    fs::write("/proc/self/setgroups", "deny")?;
    fs::write("/proc/self/uid_map", format!("{uid} {uid} 1"))?;
    fs::write("/proc/self/gid_map", format!("{gid} {gid} 1"))?;
    if local {
        backend::net::bring_lo_up()?;
    }
    if private {
        checked(unsafe {
            libc::mount(
                std::ptr::null(),
                c"/".as_ptr(),
                std::ptr::null(),
                libc::MS_REC | libc::MS_PRIVATE,
                std::ptr::null(),
            )
        })?;
    }
    Ok(())
}

const PRIVATE_FLAGS: libc::c_ulong = libc::MS_NOSUID | libc::MS_NODEV | libc::MS_NOEXEC;

pub(crate) struct PrivateMounts {
    pub(crate) procfs: PathFd,
    pub(crate) shared_memory: Option<PathFd>,
}

impl PrivateMounts {
    fn mount() -> io::Result<Self> {
        if unsafe { libc::getpid() } != 1 {
            return Err(io::Error::other("expected namespace init"));
        }
        checked(unsafe {
            libc::mount(
                c"proc".as_ptr(),
                c"/proc".as_ptr(),
                c"proc".as_ptr(),
                PRIVATE_FLAGS | libc::MS_RDONLY,
                c"subset=pid".as_ptr().cast(),
            )
        })?;
        if fs::read_link("/proc/self")? != Path::new("1")
            || Path::new("/proc/cpuinfo").try_exists()?
        {
            return Err(io::Error::other("unexpected procfs view"));
        }
        Ok(Self {
            procfs: PathFd::new("/proc").map_err(io::Error::other)?,
            shared_memory: mount_shared_memory()?,
        })
    }
}

fn mount_shared_memory() -> io::Result<Option<PathFd>> {
    // Never create a mount point on the host or follow a redirected /dev/shm.
    match fs::symlink_metadata("/dev/shm") {
        Ok(meta) if meta.is_dir() => {}
        Ok(_) => return Ok(None),
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
    }
    let mounted = checked(unsafe {
        libc::mount(
            c"tmpfs".as_ptr(),
            c"/dev/shm".as_ptr(),
            c"tmpfs".as_ptr(),
            PRIVATE_FLAGS,
            c"size=64m,mode=1777".as_ptr().cast(),
        )
    });
    match mounted {
        Ok(()) => PathFd::new("/dev/shm").map(Some).map_err(io::Error::other),
        // A host may allow private procfs but prohibit tmpfs mounts.
        Err(e) if e.kind() == io::ErrorKind::PermissionDenied => Ok(None),
        Err(e) => Err(e),
    }
}

pub struct Prepared(Option<PrivateMounts>);

impl Prepared {
    /// Called by PID 1, or directly by a child with no private procfs.
    pub fn finish(mode: Procfs, network: Network) -> io::Result<Self> {
        let mounts = match mode {
            Procfs::Private => Some(PrivateMounts::mount()?),
            Procfs::Closed => None,
        };
        if mounts.is_some() || network == Network::Local {
            drop_setup_privileges()?;
        }
        Ok(Self(mounts))
    }

    pub fn restrict(self, policy: &Policy) -> Result<(), ConfineError> {
        backend::restrict(policy, self.0)
    }
}

fn drop_setup_privileges() -> io::Result<()> {
    checked(unsafe { libc::prctl(libc::PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) })?;
    checked(unsafe {
        libc::prctl(
            libc::PR_SET_SECUREBITS,
            libc::SECBIT_NOROOT | libc::SECBIT_NOROOT_LOCKED,
            0,
            0,
            0,
        )
    })?;
    // Linux capability ABI v3. Clear effective, permitted and inheritable sets.
    let header = [0x20080522u32, 0];
    let empty = [0u32; 6];
    checked(unsafe { libc::syscall(libc::SYS_capset, header.as_ptr(), empty.as_ptr()) as i32 })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn requires_an_explicit_procfs_mode() {
        assert!(decode(b"sandbox/1\0all\0").is_err());
        assert!(decode(b"sandbox/2\0host\0all\0").is_err());
        let (mode, policy) = decode(b"sandbox/2\0private\0local\0").unwrap();
        assert_eq!(mode, Procfs::Private);
        assert_eq!(policy.network, Network::Local);
        assert_eq!(
            decode(b"sandbox/2\0closed\0none\0").unwrap().0,
            Procfs::Closed
        );
    }
}
