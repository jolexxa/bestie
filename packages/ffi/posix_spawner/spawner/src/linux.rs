use super::{
    close_child_pipes, exec, read_all, setup_stdio, wait_for, write_frame, Invocation,
    EXIT_BAD_ARGS, EXIT_SANDBOX_UNAVAIL, EXIT_SETSID,
};
use bestie_guard::{
    linux::{decode, prepare, Prepared, Procfs},
    Policy,
};
use std::{
    fs,
    io::{self, Read, Write},
    mem,
    os::{fd::AsRawFd, unix::net::UnixStream},
};

const UNSUPPORTED: i32 = 77;

fn exit(code: i32) -> ! {
    unsafe { libc::_exit(code) }
}

fn required<T, E: std::fmt::Display>(result: Result<T, E>) -> T {
    result.unwrap_or_else(|e| {
        eprintln!("spawner: {e}");
        exit(EXIT_SANDBOX_UNAVAIL)
    })
}

fn capability<T>(result: io::Result<T>) -> T {
    match result {
        Err(e)
            if matches!(
                e.raw_os_error(),
                Some(libc::EPERM | libc::EACCES | libc::ENOSYS | libc::EOPNOTSUPP | libc::EINVAL)
            ) =>
        {
            exit(UNSUPPORTED)
        }
        other => required(other),
    }
}

/// Run in a disposable spawner so the same setup is exercised as at launch.
pub(super) fn probe(args: &[String]) -> ! {
    let [mode, tier] = args else {
        exit(EXIT_BAD_ARGS)
    };
    let (mode, policy) = required(decode(format!("sandbox/2\0{mode}\0{tier}\0").as_bytes()));
    capability(prepare(mode, policy.network));
    let pid = unsafe { libc::fork() };
    if pid < 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    if pid > 0 {
        let status = required(wait_for(pid));
        if libc::WIFEXITED(status) {
            exit(libc::WEXITSTATUS(status));
        }
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    let prepared = capability(Prepared::finish(mode, policy.network));
    required(prepared.restrict(&policy));
    if mode == Procfs::Private && required(fs::read("/proc/self/maps")).is_empty() {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    exit(0)
}

pub(super) fn launch(inv: Invocation, fd: i32) -> ! {
    let Some(program) = read_all(fd) else {
        exit(EXIT_SANDBOX_UNAVAIL)
    };
    unsafe { libc::close(fd) };
    let (mode, policy) = required(decode(&program));
    required(prepare(mode, policy.network));
    if mode == Procfs::Closed {
        let pid = unsafe { libc::fork() };
        if pid < 0 {
            exit(EXIT_SANDBOX_UNAVAIL)
        }
        if pid == 0 {
            let ready = required(Prepared::finish(mode, policy.network));
            run_target(&inv, ready, &policy, None);
        }
        super::supervise(inv.status_fd, pid, &inv.mode);
    }

    let (mut outer, inner) = required(UnixStream::pair());
    required(pass_credentials(&outer));
    let init = unsafe { libc::fork() };
    if init < 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    if init == 0 {
        drop(outer);
        unsafe { libc::close(inv.status_fd) };
        namespace_init(&inv, inner, &policy);
    }
    drop(inner);
    close_child_pipes(&inv.mode);
    let pid = required(receive_pid(&outer));
    write_frame(inv.status_fd, pid);
    let mut status = [0; 4];
    required(outer.read_exact(&mut status));
    if required(wait_for(init)) != 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    write_frame(inv.status_fd, i32::from_ne_bytes(status));
    exit(0);
}

fn namespace_init(inv: &Invocation, mut channel: UnixStream, policy: &Policy) -> ! {
    if unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL, 0, 0, 0) } != 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    let ready = required(Prepared::finish(Procfs::Private, policy.network));
    // Keep init's control descriptors inaccessible to the confined process.
    if unsafe { libc::prctl(libc::PR_SET_DUMPABLE, 0, 0, 0, 0) } != 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    let target = unsafe { libc::fork() };
    if target < 0 {
        exit(EXIT_SANDBOX_UNAVAIL);
    }
    if target == 0 {
        run_target(inv, ready, policy, Some(channel));
    }
    drop(ready);
    close_child_pipes(&inv.mode);
    loop {
        let mut status = 0;
        let pid = unsafe { libc::waitpid(-1, &mut status, 0) };
        if pid == target {
            required(channel.write_all(&status.to_ne_bytes()));
            // Exiting PID 1 tears down any remaining descendants.
            exit(0);
        }
        if pid < 0 && io::Error::last_os_error().kind() != io::ErrorKind::Interrupted {
            exit(EXIT_SANDBOX_UNAVAIL);
        }
    }
}

fn run_target(
    inv: &Invocation,
    ready: Prepared,
    policy: &Policy,
    channel: Option<UnixStream>,
) -> ! {
    let pid = unsafe { libc::setsid() };
    if pid < 0 {
        exit(EXIT_SETSID);
    }
    setup_stdio(&inv.mode);
    match channel {
        Some(mut socket) => required(socket.write_all(b"P")),
        None => {
            write_frame(inv.status_fd, pid);
            unsafe { libc::close(inv.status_fd) };
        }
    }
    required(ready.restrict(policy));
    exec(&inv.target)
}

fn pass_credentials(socket: &UnixStream) -> io::Result<()> {
    let enabled: libc::c_int = 1;
    let result = unsafe {
        libc::setsockopt(
            socket.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_PASSCRED,
            (&enabled as *const i32).cast(),
            mem::size_of_val(&enabled) as _,
        )
    };
    if result < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

/// Linux translates SCM_CREDENTIALS into the receiver's PID namespace.
fn receive_pid(socket: &UnixStream) -> io::Result<i32> {
    let mut byte = 0u8;
    let mut iov = libc::iovec {
        iov_base: (&mut byte as *mut u8).cast(),
        iov_len: 1,
    };
    let mut control = [0usize; 8];
    let mut msg: libc::msghdr = unsafe { mem::zeroed() };
    msg.msg_iov = &mut iov;
    msg.msg_iovlen = 1;
    msg.msg_control = control.as_mut_ptr().cast();
    msg.msg_controllen = mem::size_of_val(&control);
    unsafe {
        let n = libc::recvmsg(socket.as_raw_fd(), &mut msg, 0);
        let header = libc::CMSG_FIRSTHDR(&msg);
        if n == 1
            && byte == b'P'
            && !header.is_null()
            && (*header).cmsg_level == libc::SOL_SOCKET
            && (*header).cmsg_type == libc::SCM_CREDENTIALS
            && (*header).cmsg_len == libc::CMSG_LEN(mem::size_of::<libc::ucred>() as _) as usize
        {
            let cred = libc::CMSG_DATA(header)
                .cast::<libc::ucred>()
                .read_unaligned();
            if cred.pid > 1 {
                return Ok(cred.pid);
            }
        }
    }
    Err(io::Error::other("missing target credentials"))
}
