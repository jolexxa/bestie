//! One JSON request per process. Image reads return raw bytes, edits return JSON.

mod create;
mod diff;
mod disk;
mod edit;
mod image;
mod lock;
#[cfg(test)]
mod scratch;
mod wire;

use std::io::{self, Read};
use std::path::Path;
use std::process;

use wire::Request;

fn main() {
    let mut input = String::new();
    if let Err(error) = io::stdin().read_to_string(&mut input) {
        fail(&format!("could not read the request: {error}"));
    }
    let request: Request = match serde_json::from_str(&input) {
        Ok(request) => request,
        Err(error) => fail(&format!("could not parse the request: {error}")),
    };
    let (Request::ReadImage { path } | Request::Edit { path, .. } | Request::Create { path, .. }) =
        &request;
    if !Path::new(path).is_absolute() {
        fail("`path` must be absolute");
    }
    let answered = match &request {
        Request::ReadImage { path } => {
            if let Err(status) = image::read(path, io::stdout().lock()) {
                process::exit(status as i32);
            }
            return;
        }
        Request::Edit {
            path,
            old,
            new,
            replace_all,
        } => {
            if old.is_empty() {
                fail("`old` must not be empty");
            }
            edit::edit(path, old, new, *replace_all)
        }
        Request::Create { path, contents } => create::create(path, contents),
    };
    match answered {
        Ok(reply) => {
            let json = serde_json::to_string(&reply)
                .unwrap_or_else(|error| fail(&format!("could not encode the reply: {error}")));
            println!("{json}");
        }
        Err(disk::Failure(message)) => fail(&message),
    }
}

fn fail(message: &str) -> ! {
    eprintln!("bestie_edit: {message}");
    process::exit(2);
}
