//! The Briareus desktop window.
//!
//! The window is a webview that shows the frontend. This shell starts a Briareus session
//! server (`briareus serve`) as a child process, reads the line that reports the server's
//! port and token, and passes both to the page. It also stores the pane layout in the
//! application's configuration directory and saves pictures through a native dialog.
//! All state of a design stays in the session server.

use std::ffi::OsString;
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

/// The `briareus` executable that an installer places among the application's resources,
/// in the folder `backend` (`tauri.bundle.conf.json`), if it is there.
pub fn bundled_server(resources: Option<PathBuf>) -> Option<String> {
    let name = if cfg!(windows) { "briareus.exe" } else { "briareus" };
    let exe = resources?.join("backend").join("bin").join(name);
    exe.is_file().then(|| exe.to_string_lossy().into_owned())
}

/// The program and the arguments that start the session server.
///
/// With `serve`, a built `briareus` executable runs. `serve` comes from the environment
/// variable `BRIAREUS_SERVE`, or from the installer's bundled executable otherwise. Without
/// `serve`, `julia` runs the package in the directory `project`, which takes longer to
/// start. `design` is a design file to open. The arguments set no thread count, so the
/// server reads its thread count from `JULIA_NUM_THREADS` ([`server_threads`]).
pub fn server_invocation(serve: Option<&str>, julia: &str, project: &str, design: Option<&str>) -> (String, Vec<String>) {
    let (program, mut args) = match serve {
        Some(executable) => (executable.to_string(), Vec::new()),
        None => (
            julia.to_string(),
            vec![
                format!("--project={project}"),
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

/// The value of `JULIA_NUM_THREADS` for the session server, given its value in the
/// window's environment and the number of performance cores ([`performance_cores`]). A
/// built `briareus` executable reads its thread count only from this variable and
/// otherwise runs on one thread. A value set by the user passes through unchanged. When
/// the variable is unset or empty, the server runs one thread per performance core, or
/// `auto` (one thread per CPU thread) when the core count is unknown.
pub fn server_threads(current: Option<OsString>, cores: Option<usize>) -> OsString {
    match (current.filter(|value| !value.is_empty()), cores.filter(|&n| n > 0)) {
        (Some(value), _) => value,
        (None, Some(n)) => OsString::from(n.to_string()),
        (None, None) => OsString::from("auto"),
    }
}

/// The number of physical performance cores that this process may use. On a hybrid CPU,
/// such as an Intel Core i9-12900K with 8 performance and 8 efficiency cores, the count
/// excludes the efficiency cores and the second hardware thread of each core. Julia
/// threads that run BLAS or long loops gain little from either. Each thread also commits
/// its stack and an OpenBLAS buffer on Windows. The count is at most the number of CPU
/// threads available to the process, and it is `None` when detection fails.
fn performance_cores() -> Option<usize> {
    let cores = gdt_cpus::num_performance_cores().ok()?;
    let available = std::thread::available_parallelism().map_or(cores, |n| n.get());
    Some(cores.min(available))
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
fn start_server(server: Arc<Server>, design: Option<String>, bundled: Option<String>) {
    std::thread::spawn(move || {
        let serve = std::env::var("BRIAREUS_SERVE").ok().or(bundled);
        let julia = std::env::var("JULIA").unwrap_or_else(|_| "julia".to_string());
        let project = std::env::var("BRIAREUS_PROJECT").unwrap_or_else(|_| default_project());
        let (program, args) = server_invocation(serve.as_deref(), &julia, &project, design.as_deref());
        let mut command = Command::new(&program);
        command.args(&args).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
        command.env("JULIA_NUM_THREADS", server_threads(std::env::var_os("JULIA_NUM_THREADS"), performance_cores()));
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

/// Returns the suggested file name for an image save dialog, with the file type's display
/// name and extension. The page sends `name`. The function accepts a name that contains
/// only letters, digits, `.`, `-`, and `_` and ends in `.png` or `.svg`. Any other name
/// falls back to the default name for a 3D view image.
pub fn picture_file(name: Option<&str>) -> (String, &'static str, &'static str) {
    let plain = |name: &&str| !name.starts_with('.') && name.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_'));
    match name.filter(plain) {
        Some(name) if name.ends_with(".png") => (name.to_string(), "PNG image", "png"),
        Some(name) if name.ends_with(".svg") => (name.to_string(), "SVG drawing", "svg"),
        _ => ("briareus-view.png".to_string(), "PNG image", "png"),
    }
}

/// Opens a save dialog for an image and writes the image to the selected path. The request
/// body contains the image bytes, and the `file-name` header gives the suggested name. Returns
/// `true` if a file was written.
#[tauri::command]
async fn save_picture(app: AppHandle, request: tauri::ipc::Request<'_>) -> Result<bool, String> {
    let tauri::ipc::InvokeBody::Raw(bytes) = request.body() else {
        return Err("The picture must arrive as bytes.".to_string());
    };
    let bytes = bytes.clone();
    let (name, kind, extension) = picture_file(request.headers().get("file-name").and_then(|value| value.to_str().ok()));
    let choice = app.dialog().file().add_filter(kind, &[extension]).set_file_name(name).blocking_save_file();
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

/// Whether the shell opens `url` in another program: only web pages and local files, so a
/// page cannot start a program through another scheme.
pub fn openable_url(url: &str) -> bool {
    let lower = url.to_ascii_lowercase();
    ["https://", "http://", "file:///"].iter().any(|scheme| lower.starts_with(scheme)) && !url.chars().any(char::is_control)
}

/// Open a web page or a local file, such as the documentation, in the default program.
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    if !openable_url(&url) {
        return Err(format!("not a web or file address: {url}"));
    }
    #[cfg(target_os = "windows")]
    let mut command = {
        // `explorer` opens the address with its default program, without a shell between.
        let mut command = std::process::Command::new("explorer");
        command.arg(&url);
        command
    };
    #[cfg(target_os = "macos")]
    let mut command = {
        let mut command = std::process::Command::new("open");
        command.arg(&url);
        command
    };
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    let mut command = {
        let mut command = std::process::Command::new("xdg-open");
        command.arg(&url);
        command
    };
    command.spawn().map(|_| ()).map_err(|error| error.to_string())
}

/// Ask for a folder to read. Returns the folder's path, or nothing when the user cancels.
#[tauri::command]
async fn pick_folder(app: AppHandle, title: String) -> Option<String> {
    let path = app.dialog().file().set_title(title).blocking_pick_folder()?.into_path().ok()?;
    Some(path.to_string_lossy().into_owned())
}

/// Opens a save dialog for a file that the session server writes. Returns the selected
/// path, or `None` when the user cancels.
#[tauri::command]
async fn pick_save_file(app: AppHandle, title: String, name: String, filters: Vec<FileFilter>) -> Option<String> {
    let mut dialog = app.dialog().file().set_title(title).set_file_name(name);
    for filter in &filters {
        let extensions: Vec<&str> = filter.extensions.iter().map(String::as_str).collect();
        dialog = dialog.add_filter(&filter.name, &extensions);
    }
    let path = dialog.blocking_save_file()?.into_path().ok()?;
    Some(path.to_string_lossy().into_owned())
}

/// A plot shown in a separate window. `title` is the window title, and `query` is the
/// query string of the page address, which encodes the plot and its view state.
#[derive(Clone, Debug, PartialEq, Serialize, serde::Deserialize)]
pub struct PlotWindow {
    pub title: String,
    pub query: String,
}

/// The open plot windows, keyed by plot. The shell saves this list to the application's
/// configuration directory and reopens the same windows at the next start. The
/// window-state plugin saves each window's bounds under the window label, and
/// `keep_on_screen` moves a reopened window whose title bar lies on no attached monitor.
struct PlotWindows {
    open: Mutex<std::collections::BTreeMap<String, PlotWindow>>,
    /// Set when the main window closes. Plot windows that close afterward remain in the list.
    closing: std::sync::atomic::AtomicBool,
}

/// Returns the window label for a plot. A valid plot name contains only lowercase letters,
/// digits, and `_`. Returns `None` for any other name.
pub fn plot_window_label(plot: &str) -> Option<String> {
    let known = !plot.is_empty() && plot.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_');
    known.then(|| format!("plot-{plot}"))
}

/// Parses the saved plot window list. Invalid text returns an empty list, and the parser
/// drops any entry whose plot name has no valid window label.
pub fn parse_plot_windows(text: &str) -> std::collections::BTreeMap<String, PlotWindow> {
    let mut windows: std::collections::BTreeMap<String, PlotWindow> = serde_json::from_str(text).unwrap_or_default();
    windows.retain(|plot, _| plot_window_label(plot).is_some());
    windows
}

fn plot_windows_file(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(app.path().app_config_dir().map_err(|error| error.to_string())?.join("plot-windows.json"))
}

// Losing the list only means that no plot window reopens, so a failed write is not reported.
fn save_plot_windows(app: &AppHandle, windows: &std::collections::BTreeMap<String, PlotWindow>) {
    let Ok(file) = plot_windows_file(app) else { return };
    if let Some(folder) = file.parent() {
        let _ = std::fs::create_dir_all(folder);
    }
    if let Ok(text) = serde_json::to_string(windows) {
        let _ = std::fs::write(file, text);
    }
}

/// A rectangle in physical screen pixels: the top-left corner and the size.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScreenRect {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

/// The title-bar height, in pixels, that must lie on a screen.
const TITLE_BAR: i32 = 32;
/// The minimum title-bar width, in pixels, that must lie on one screen.
const TITLE_GRIP: i32 = 120;

/// Returns `true` when the window's title bar lies on one of the monitor work areas, so
/// that the user can move the window. The window's top strip must lie on one work area
/// over a width of `TITLE_GRIP` pixels, or over the full window width for a narrower
/// window. The window-state plugin restores a saved position when any window corner lies
/// on a monitor, so the plugin can restore a window whose title bar lies above or beside
/// every screen.
pub fn title_bar_on_screen(window: ScreenRect, work_areas: &[ScreenRect]) -> bool {
    let grip = TITLE_GRIP.min(window.width as i32);
    work_areas.iter().any(|area| {
        let overlap = (window.x + window.width as i32).min(area.x + area.width as i32) - window.x.max(area.x);
        let top = window.y >= area.y && window.y + TITLE_BAR <= area.y + area.height as i32;
        top && overlap >= grip
    })
}

/// Returns the bounds that center a window on the work area `primary`. A window larger
/// than the work area shrinks to fit it.
pub fn centered_on(window: ScreenRect, primary: ScreenRect) -> ScreenRect {
    let width = window.width.min(primary.width);
    let height = window.height.min(primary.height);
    ScreenRect {
        x: primary.x + ((primary.width - width) / 2) as i32,
        y: primary.y + ((primary.height - height) / 2) as i32,
        width,
        height,
    }
}

fn work_area(monitor: &tauri::Monitor) -> ScreenRect {
    let area = monitor.work_area();
    ScreenRect { x: area.position.x, y: area.position.y, width: area.size.width, height: area.size.height }
}

/// Moves a window to the center of the primary monitor when its title bar lies on no
/// monitor, for example after the window-state plugin restores a position on a detached
/// monitor. A maximized window is left in place.
fn keep_on_screen(window: &tauri::WebviewWindow) -> Result<(), String> {
    let error = |error: tauri::Error| error.to_string();
    if window.is_maximized().map_err(error)? {
        return Ok(());
    }
    let position = window.outer_position().map_err(error)?;
    let size = window.outer_size().map_err(error)?;
    let bounds = ScreenRect { x: position.x, y: position.y, width: size.width, height: size.height };
    let monitors = window.available_monitors().map_err(error)?;
    let areas: Vec<ScreenRect> = monitors.iter().map(work_area).collect();
    if title_bar_on_screen(bounds, &areas) {
        return Ok(());
    }
    let Some(primary) = window.primary_monitor().map_err(error)?.or_else(|| monitors.into_iter().next()) else {
        return Ok(());
    };
    let target = centered_on(bounds, work_area(&primary));
    if target.width != bounds.width || target.height != bounds.height {
        window.set_size(tauri::PhysicalSize::new(target.width, target.height)).map_err(error)?;
    }
    window.set_position(tauri::PhysicalPosition::new(target.x, target.y)).map_err(error)
}

fn show_plot_window(app: &AppHandle, plot: &str, window: &PlotWindow) -> Result<(), String> {
    let label = plot_window_label(plot).ok_or_else(|| format!("`{plot}` is not a plot."))?;
    if let Some(open) = app.get_webview_window(&label) {
        let _ = open.unminimize();
        return open.set_focus().map_err(|error| error.to_string());
    }
    let address = tauri::WebviewUrl::App(format!("index.html?{}", window.query).into());
    let opened = tauri::WebviewWindowBuilder::new(app, &label, address)
        .title(format!("{}, Briareus", window.title))
        .inner_size(760.0, 560.0)
        .min_inner_size(360.0, 280.0)
        .background_color(PAGE_COLOR)
        .build()
        .map_err(|error| error.to_string())?;
    // A window that the check fails to move still opens, at the position that the plugin restored.
    let _ = keep_on_screen(&opened);
    Ok(())
}

/// The window color before the page loads, which is the page's background. The main
/// window has the same color in `tauri.conf.json`.
const PAGE_COLOR: tauri::window::Color = tauri::window::Color(255, 255, 255, 255);

/// The label of the Help window.
const HELP_WINDOW: &str = "help";

/// Returns the query string of the Help window's address. The page sends `query`, which
/// encodes the topic and the session number. The function accepts a query that contains
/// only letters, digits, `.`, `_`, `=`, and `&`. Any other query falls back to the first
/// Help page.
pub fn help_window_query(query: &str) -> String {
    let plain = !query.is_empty() && query.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '=' | '&'));
    if plain && query.split('&').any(|pair| pair.starts_with("help=")) {
        query.to_string()
    } else {
        "help=".to_string()
    }
}

/// Opens the Help window at the topic in `query`, or focuses the window if it is already
/// open. The page sends each later topic to the open window, so the shell does not load
/// that window again. The Help window shows static topics and calls no command, so no
/// capability lists its label.
#[tauri::command]
async fn open_help_window(app: AppHandle, query: String) -> Result<(), String> {
    if let Some(open) = app.get_webview_window(HELP_WINDOW) {
        let _ = open.unminimize();
        return open.set_focus().map_err(|error| error.to_string());
    }
    let address = tauri::WebviewUrl::App(format!("index.html?{}", help_window_query(&query)).into());
    let opened = tauri::WebviewWindowBuilder::new(&app, HELP_WINDOW, address)
        .title("Help, Briareus")
        .inner_size(720.0, 640.0)
        .min_inner_size(420.0, 320.0)
        .background_color(PAGE_COLOR)
        .build()
        .map_err(|error| error.to_string())?;
    let _ = keep_on_screen(&opened);
    Ok(())
}

/// Opens a plot in a separate window, or focuses the window if it is already open.
#[tauri::command]
async fn open_plot_window(app: AppHandle, plots: State<'_, PlotWindows>, plot: String, title: String, query: String) -> Result<(), String> {
    let window = PlotWindow { title, query };
    show_plot_window(&app, &plot, &window)?;
    let mut open = plots.open.lock().unwrap();
    open.insert(plot, window);
    save_plot_windows(&app, &open);
    Ok(())
}

// Closing a plot window removes it from the saved list. Closing the main window also
// closes the plot windows, and those windows remain in the list so that they reopen at the
// next start.
fn on_window_event(window: &tauri::Window, event: &tauri::WindowEvent) {
    let tauri::WindowEvent::Destroyed = event else { return };
    let app = window.app_handle();
    let plots = app.state::<PlotWindows>();
    if window.label() == "main" {
        plots.closing.store(true, std::sync::atomic::Ordering::SeqCst);
        for (label, other) in app.webview_windows() {
            if label != "main" {
                let _ = other.close();
            }
        }
    } else if let Some(plot) = window.label().strip_prefix("plot-") {
        if !plots.closing.load(std::sync::atomic::Ordering::SeqCst) {
            let mut open = plots.open.lock().unwrap();
            open.remove(plot);
            save_plot_windows(app, &open);
        }
    }
}

pub fn run() {
    let server = Arc::new(Server::new());
    let app = tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_window_state::Builder::default().build())
        .manage(server.clone())
        .manage(PlotWindows { open: Mutex::new(Default::default()), closing: false.into() })
        .invoke_handler(tauri::generate_handler![
            session_endpoint,
            load_layout,
            save_layout,
            save_picture,
            pick_file,
            pick_folder,
            pick_save_file,
            open_url,
            open_plot_window,
            open_help_window
        ])
        .on_window_event(on_window_event)
        .setup(move |app| {
            let bundled = bundled_server(app.path().resource_dir().ok());
            start_server(server.clone(), design_argument(std::env::args()), bundled);
            if let Some(main) = app.get_webview_window("main") {
                let _ = keep_on_screen(&main);
            }
            // Reopen the plot windows from the previous run. A window that fails to open
            // is dropped from the list, and its plot remains available in the main window.
            let handle = app.handle();
            let saved = plot_windows_file(handle).ok().and_then(|file| std::fs::read_to_string(file).ok()).map(|text| parse_plot_windows(&text));
            let plots = handle.state::<PlotWindows>();
            let mut open = plots.open.lock().unwrap();
            for (plot, window) in saved.unwrap_or_default() {
                if show_plot_window(handle, &plot, &window).is_ok() {
                    open.insert(plot, window);
                }
            }
            save_plot_windows(handle, &open);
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
        assert!(!args.iter().any(|arg| arg.starts_with("--threads") || arg.starts_with("-t")));
    }

    #[test]
    fn sets_the_server_threads() {
        // one thread per performance core, unless the user sets the variable
        assert_eq!(server_threads(None, Some(8)), OsString::from("8"));
        assert_eq!(server_threads(Some(OsString::new()), Some(8)), OsString::from("8"));
        assert_eq!(server_threads(Some(OsString::from("3")), Some(8)), OsString::from("3"));
        assert_eq!(server_threads(Some(OsString::from("4,1")), None), OsString::from("4,1"));
        // `auto` when the core count is unknown
        assert_eq!(server_threads(None, None), OsString::from("auto"));
        assert_eq!(server_threads(None, Some(0)), OsString::from("auto"));
        // this machine's count is positive and at most its CPU threads
        let cores = performance_cores().expect("the performance cores are detected");
        assert!(cores >= 1 && cores <= std::thread::available_parallelism().unwrap().get());
    }

    #[test]
    fn finds_the_bundled_server() {
        let dir = std::env::temp_dir().join(format!("briareus-bundle-{}", std::process::id()));
        let bin = dir.join("backend").join("bin");
        std::fs::create_dir_all(&bin).unwrap();
        assert_eq!(bundled_server(Some(dir.clone())), None);
        assert_eq!(bundled_server(None), None);
        let exe = bin.join(if cfg!(windows) { "briareus.exe" } else { "briareus" });
        std::fs::write(&exe, b"").unwrap();
        assert_eq!(bundled_server(Some(dir.clone())), Some(exe.to_string_lossy().into_owned()));
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn names_a_saved_picture() {
        assert_eq!(picture_file(Some("briareus-slice.svg")), ("briareus-slice.svg".to_string(), "SVG drawing", "svg"));
        assert_eq!(picture_file(Some("briareus-flux-map.png")), ("briareus-flux-map.png".to_string(), "PNG image", "png"));
        // Missing names, unsupported file types, and paths fall back to the 3D view default.
        let fallback = ("briareus-view.png".to_string(), "PNG image", "png");
        assert_eq!(picture_file(None), fallback);
        assert_eq!(picture_file(Some("plot.exe")), fallback);
        assert_eq!(picture_file(Some("../plot.png")), fallback);
        assert_eq!(picture_file(Some(".png")), fallback);
    }

    #[test]
    fn labels_a_plot_window() {
        assert_eq!(plot_window_label("flux_map"), Some("plot-flux_map".to_string()));
        assert_eq!(plot_window_label(""), None);
        assert_eq!(plot_window_label("main"), Some("plot-main".to_string()));
        assert_eq!(plot_window_label("a/b"), None);
        assert_eq!(plot_window_label("Slice"), None);
    }

    #[test]
    fn reads_the_query_of_the_help_window() {
        assert_eq!(help_window_query("help=start.keys&session=51234"), "help=start.keys&session=51234");
        assert_eq!(help_window_query("help=&session=0"), "help=&session=0");
        // An empty query, a query for another window, and a query with other characters
        // open the first Help page.
        assert_eq!(help_window_query(""), "help=");
        assert_eq!(help_window_query("plot=slice"), "help=");
        assert_eq!(help_window_query("help=start.keys#x"), "help=");
        assert_eq!(help_window_query("help=a%2Fb"), "help=");
    }

    #[test]
    fn checks_that_a_title_bar_lies_on_a_screen() {
        let rect = |x, y, width, height| ScreenRect { x, y, width, height };
        // The primary screen lies at the origin, and a second screen lies to its right.
        let screens = [rect(0, 0, 1920, 1040), rect(1920, 0, 2560, 1400)];
        assert!(title_bar_on_screen(rect(100, 100, 760, 560), &screens));
        assert!(title_bar_on_screen(rect(3000, 200, 760, 560), &screens));
        // A window that spans both screens passes with 200 pixels of its title bar on the first.
        assert!(title_bar_on_screen(rect(1720, 50, 760, 560), &screens));
        // With the second screen detached, the plugin restores this window because its
        // bottom-left corner lies on the primary screen, but its title bar lies above that screen.
        assert!(!title_bar_on_screen(rect(400, -540, 760, 560), &screens[..1]));
        // Neither a window on the detached screen nor a window with 60 pixels of title bar
        // on the primary screen passes.
        assert!(!title_bar_on_screen(rect(3000, 200, 760, 560), &screens[..1]));
        assert!(!title_bar_on_screen(rect(1860, 100, 760, 560), &screens[..1]));
        // A narrow window passes only with its full width on a screen.
        assert!(title_bar_on_screen(rect(0, 0, 80, 300), &screens));
        assert!(!title_bar_on_screen(rect(1900, 0, 80, 300), &screens[..1]));
        assert!(!title_bar_on_screen(rect(100, 100, 760, 560), &[]));
    }

    #[test]
    fn opens_only_web_and_file_addresses() {
        assert!(openable_url("https://example.org/docs/gui/"));
        assert!(openable_url("HTTP://localhost:8000/gui.html"));
        assert!(openable_url("file:///C:/Briareus/docs/build/gui.html"));
        assert!(!openable_url("C:/Windows/System32/cmd.exe"));
        assert!(!openable_url("ms-settings:privacy"));
        assert!(!openable_url("file://server/share/run.bat"));
        assert!(!openable_url("https://example.org/\n/bad"));
    }

    #[test]
    fn centers_a_window_on_the_primary_screen() {
        let rect = |x, y, width, height| ScreenRect { x, y, width, height };
        let primary = rect(0, 0, 1920, 1040);
        assert_eq!(centered_on(rect(3000, 200, 760, 560), primary), rect(580, 240, 760, 560));
        // A window larger than the screen shrinks to the screen size.
        assert_eq!(centered_on(rect(-3000, 0, 2560, 1400), primary), primary);
        // This primary screen's work area starts below a taskbar at the top of the screen.
        assert_eq!(centered_on(rect(0, 0, 760, 560), rect(0, 40, 1920, 1040)), rect(580, 280, 760, 560));
    }

    #[test]
    fn reads_the_list_of_plot_windows() {
        let text = r#"{"slice":{"title":"1ω Slice","query":"plot=slice"},"a b":{"title":"x","query":"y"}}"#;
        let windows = parse_plot_windows(text);
        assert_eq!(windows.len(), 1);
        assert_eq!(windows["slice"], PlotWindow { title: "1ω Slice".to_string(), query: "plot=slice".to_string() });
        assert_eq!(parse_plot_windows(&serde_json::to_string(&windows).unwrap()), windows);
        assert!(parse_plot_windows("not a list").is_empty());
        assert!(parse_plot_windows("[1, 2]").is_empty());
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
