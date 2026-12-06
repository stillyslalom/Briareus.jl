//! The Briareus desktop window.
//!
//! The window is a webview that shows the frontend. This shell starts a Briareus session
//! server (`briareus serve`) as a child process, reads the line that reports the server's
//! port and token, and gives both to the page. It also keeps the pane layout in the
//! application's configuration directory and saves pictures through a native dialog.
//! All state of a design stays in the session server.

use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Condvar, Mutex};

use serde::Serialize;
use tauri::{AppHandle, Manager, RunEvent, State};
use tauri_plugin_dialog::DialogExt;

/// Where the page connects: the session server's port on 127.0.0.1 and its token.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Endpoint {
    pub port: u16,
    pub token: String,
}

/// Parse the line of JSON that `briareus serve` prints once it listens.
pub fn parse_ready_line(line: &str) -> Result<Endpoint, String> {
    let unexpected = || format!("The session server printed an unexpected line: {line}");
    let value: serde_json::Value = serde_json::from_str(line).map_err(|_| unexpected())?;
    if value.get("briareus").and_then(|v| v.as_str()) != Some("serve") {
        return Err(unexpected());
    }
    let port = value.get("port").and_then(|v| v.as_u64()).and_then(|p| u16::try_from(p).ok());
    let token = value.get("token").and_then(|v| v.as_str());
    match (port, token) {
        (Some(port), Some(token)) if port > 0 && !token.is_empty() => Ok(Endpoint { port, token: token.to_string() }),
        _ => Err(unexpected()),
    }
}

/// The program and the arguments that start the session server.
///
/// With `serve` (the environment variable `BRIAREUS_SERVE`), a built `briareus` executable
/// runs. Otherwise `julia` runs the package in the directory `project`, which takes longer
/// to start. `design` is a design file to open.
pub fn server_invocation(serve: Option<&str>, julia: &str, project: &str, design: Option<&str>) -> (String, Vec<String>) {
    let (program, mut args) = match serve {
        Some(executable) => (executable.to_string(), Vec::new()),
        None => (
            julia.to_string(),
            vec![
                format!("--project={project}"),
                "--threads=auto".to_string(),
                "-e".to_string(),
                "using BriareusGUI; exit(BriareusGUI._main(ARGS))".to_string(),
            ],
        ),
    };
    args.push("serve".to_string());
    // The server stops when this process ends, because the server's input then closes.
    args.push("--exit-on-eof".to_string());
    if let Some(design) = design {
        args.push(design.to_string());
    }
    (program, args)
}

/// The design file on the application's command line: the first argument that is no option.
pub fn design_argument<I: IntoIterator<Item = String>>(args: I) -> Option<String> {
    args.into_iter().skip(1).find(|arg| !arg.starts_with('-'))
}

enum Start {
    Pending,
    Ready(Endpoint),
    Failed(String),
}

struct ServerState {
    start: Start,
    child: Option<Child>,
    stopped: bool,
}

/// The session server of this window: how its start went, and the child process.
struct Server {
    state: Mutex<ServerState>,
    changed: Condvar,
}

impl Server {
    fn new() -> Self {
        Server { state: Mutex::new(ServerState { start: Start::Pending, child: None, stopped: false }), changed: Condvar::new() }
    }

    fn finish(&self, start: Start) {
        self.state.lock().unwrap().start = start;
        self.changed.notify_all();
    }

    /// Wait until the server listens or has failed to start.
    fn endpoint(&self) -> Result<Endpoint, String> {
        let mut state = self.state.lock().unwrap();
        loop {
            match &state.start {
                Start::Ready(endpoint) => return Ok(endpoint.clone()),
                Start::Failed(reason) => return Err(reason.clone()),
                Start::Pending => state = self.changed.wait(state).unwrap(),
            }
        }
    }

    /// Stop the server when the application exits. Closing the server's input ends a
    /// server that listens. A server that is still starting is stopped as a process.
    fn stop(&self) {
        let mut state = self.state.lock().unwrap();
        state.stopped = true;
        if let Some(mut child) = state.child.take() {
            drop(child.stdin.take());
            let listening = matches!(state.start, Start::Ready(_));
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
            while listening && std::time::Instant::now() < deadline {
                if let Ok(Some(_)) = child.try_wait() {
                    return;
                }
                std::thread::sleep(std::time::Duration::from_millis(50));
            }
            kill_tree(&mut child);
        }
    }
}

// The `julia` command of juliaup is a launcher that runs Julia as its child, so on Windows
// the whole process tree is stopped.
fn kill_tree(child: &mut Child) {
    #[cfg(windows)]
    {
        let mut kill = Command::new("taskkill");
        kill.args(["/PID", &child.id().to_string(), "/T", "/F"]).stdout(Stdio::null()).stderr(Stdio::null());
        hide_console(&mut kill);
        let _ = kill.status();
    }
    let _ = child.kill();
    let _ = child.wait();
}

// A child process of a windowed application otherwise opens a console window on Windows.
fn hide_console(command: &mut Command) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
    #[cfg(not(windows))]
    let _ = command;
}

// The Julia project of a development build: the BriareusGUI package of this checkout.
fn default_project() -> String {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("..").to_string_lossy().into_owned()
}

/// Start the session server on a thread that reads its output. The first line of the
/// output reports the port and the token. The last lines of the error output explain a
/// server that stops before it listens.
fn start_server(server: Arc<Server>, design: Option<String>) {
    std::thread::spawn(move || {
        let serve = std::env::var("BRIAREUS_SERVE").ok();
        let julia = std::env::var("JULIA").unwrap_or_else(|_| "julia".to_string());
        let project = std::env::var("BRIAREUS_PROJECT").unwrap_or_else(|_| default_project());
        let (program, args) = server_invocation(serve.as_deref(), &julia, &project, design.as_deref());
        let mut command = Command::new(&program);
        command.args(&args).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
        hide_console(&mut command);
        let mut child = match command.spawn() {
            Ok(child) => child,
            Err(error) => return server.finish(Start::Failed(format!("The program `{program}` did not run: {error}"))),
        };
        let stdout = child.stdout.take().expect("the output is piped");
        let stderr = child.stderr.take().expect("the error output is piped");
        {
            let mut state = server.state.lock().unwrap();
            if state.stopped {
                drop(state);
                kill_tree(&mut child);
                return;
            }
            state.child = Some(child);
        }
        let errors = Arc::new(Mutex::new(Vec::<String>::new()));
        let kept = errors.clone();
        std::thread::spawn(move || {
            for line in BufReader::new(stderr).lines().map_while(Result::ok) {
                eprintln!("{line}");
                let mut lines = kept.lock().unwrap();
                lines.push(line);
                if lines.len() > 12 {
                    lines.remove(0);
                }
            }
        });
        let mut lines = BufReader::new(stdout).lines();
        match lines.next() {
            Some(Ok(line)) => server.finish(match parse_ready_line(&line) {
                Ok(endpoint) => Start::Ready(endpoint),
                Err(reason) => Start::Failed(reason),
            }),
            _ => {
                // The error output is read on another thread, which may still hold its last lines.
                std::thread::sleep(std::time::Duration::from_millis(200));
                let tail = errors.lock().unwrap().join("\n");
                let detail = if tail.is_empty() { String::new() } else { format!(":\n{tail}") };
                server.finish(Start::Failed(format!("The session server stopped before it listened{detail}")));
            }
        }
        // Read the rest of the output, so that the server never waits on a full pipe.
        for _ in lines {}
    });
}

/// The session server's port and token, once the server listens.
#[tauri::command]
async fn session_endpoint(server: State<'_, Arc<Server>>) -> Result<Endpoint, String> {
    let server = server.inner().clone();
    tauri::async_runtime::spawn_blocking(move || server.endpoint()).await.map_err(|error| error.to_string())?
}

fn layout_file(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(app.path().app_config_dir().map_err(|error| error.to_string())?.join("layout.json"))
}

/// The saved pane layout, or nothing before the first save.
#[tauri::command]
fn load_layout(app: AppHandle) -> Option<String> {
    std::fs::read_to_string(layout_file(&app).ok()?).ok()
}

/// Keep the pane layout in the application's configuration directory.
#[tauri::command]
fn save_layout(app: AppHandle, text: String) -> Result<(), String> {
    let file = layout_file(&app)?;
    if let Some(folder) = file.parent() {
        std::fs::create_dir_all(folder).map_err(|error| error.to_string())?;
    }
    std::fs::write(file, text).map_err(|error| error.to_string())
}

/// Ask where to save a PNG image and write it. The request's body holds the image bytes.
/// Returns whether a file was written.
#[tauri::command]
async fn save_picture(app: AppHandle, request: tauri::ipc::Request<'_>) -> Result<bool, String> {
    let tauri::ipc::InvokeBody::Raw(bytes) = request.body() else {
        return Err("The picture must arrive as bytes.".to_string());
    };
    let bytes = bytes.clone();
    let choice = app.dialog().file().add_filter("PNG image", &["png"]).set_file_name("briareus-view.png").blocking_save_file();
    let Some(path) = choice.and_then(|file| file.into_path().ok()) else {
        return Ok(false);
    };
    std::fs::write(path, bytes).map_err(|error| error.to_string())?;
    Ok(true)
}

/// One line of a file dialog's type list: a name and the file extensions that it shows.
#[derive(serde::Deserialize)]
struct FileFilter {
    name: String,
    extensions: Vec<String>,
}

/// Ask for a file to read. Returns the file's path, or nothing when the user cancels.
#[tauri::command]
async fn pick_file(app: AppHandle, title: String, filters: Vec<FileFilter>) -> Option<String> {
    let mut dialog = app.dialog().file().set_title(title);
    for filter in &filters {
        let extensions: Vec<&str> = filter.extensions.iter().map(String::as_str).collect();
        dialog = dialog.add_filter(&filter.name, &extensions);
    }
    let path = dialog.blocking_pick_file()?.into_path().ok()?;
    Some(path.to_string_lossy().into_owned())
}

pub fn run() {
    let server = Arc::new(Server::new());
    let app = tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_window_state::Builder::default().build())
        .manage(server.clone())
        .invoke_handler(tauri::generate_handler![session_endpoint, load_layout, save_layout, save_picture, pick_file])
        .setup(move |_app| {
            start_server(server.clone(), design_argument(std::env::args()));
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("the Briareus window did not start");
    app.run(|handle, event| {
        if let RunEvent::Exit = event {
            handle.state::<Arc<Server>>().stop();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_ready_line() {
        let line = r#"{"briareus":"serve","protocol":3,"port":51234,"token":"abc123"}"#;
        assert_eq!(parse_ready_line(line), Ok(Endpoint { port: 51234, token: "abc123".to_string() }));
        // another program's line, a line that is no JSON, and a line without a usable port or token
        assert!(parse_ready_line(r#"{"briareus":"other","port":1,"token":"t"}"#).is_err());
        assert!(parse_ready_line("Precompiling BriareusGUI...").is_err());
        assert!(parse_ready_line(r#"{"briareus":"serve","port":0,"token":"t"}"#).is_err());
        assert!(parse_ready_line(r#"{"briareus":"serve","port":70000,"token":"t"}"#).is_err());
        assert!(parse_ready_line(r#"{"briareus":"serve","port":8000,"token":""}"#).is_err());
    }

    #[test]
    fn builds_the_server_command() {
        let (program, args) = server_invocation(Some("C:/apps/briareus.exe"), "julia", "unused", Some("shot.briar"));
        assert_eq!(program, "C:/apps/briareus.exe");
        assert_eq!(args, ["serve", "--exit-on-eof", "shot.briar"]);
        let (program, args) = server_invocation(None, "julia", "/checkout/BriareusGUI", None);
        assert_eq!(program, "julia");
        assert_eq!(args[0], "--project=/checkout/BriareusGUI");
        assert_eq!(args[args.len() - 2..], ["serve", "--exit-on-eof"]);
        assert!(args.contains(&"-e".to_string()));
    }

    #[test]
    fn finds_the_design_argument() {
        let args = |list: &[&str]| list.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        assert_eq!(design_argument(args(&["briareus", "shot.briar"])), Some("shot.briar".to_string()));
        assert_eq!(design_argument(args(&["briareus", "--flag", "a.vrw", "b.vrw"])), Some("a.vrw".to_string()));
        assert_eq!(design_argument(args(&["briareus"])), None);
    }

    #[test]
    fn reports_a_start_to_every_waiter() {
        let server = Arc::new(Server::new());
        let waiter = {
            let server = server.clone();
            std::thread::spawn(move || server.endpoint())
        };
        server.finish(Start::Ready(Endpoint { port: 9, token: "t".to_string() }));
        assert_eq!(waiter.join().unwrap(), Ok(Endpoint { port: 9, token: "t".to_string() }));
        assert_eq!(server.endpoint().unwrap().port, 9);
        let failed = Server::new();
        failed.finish(Start::Failed("no julia".to_string()));
        assert_eq!(failed.endpoint(), Err("no julia".to_string()));
    }
}
