//! The parts of the system libcurl the engine uses.
use crate::util::{Fail, Result};
use libc::{c_char, c_int, c_long, c_uint, c_void, size_t};
use std::ffi::{CStr, CString};

pub type Code = c_int;

macro_rules! options {
    ($($name:ident = $value:expr),* $(,)?) => { $(pub const $name: c_int = $value;)* };
}
options!(
    PROXY = 10004, URL = 10002, USERPWD = 10005, SSLCERT = 10025, KEYPASSWD = 10026, COOKIEFILE = 10031, CUSTOMREQUEST = 10036,
    CAINFO = 10065, SSLKEY = 10087, ACCEPT_ENCODING = 10102, COOKIELIST = 10135, NOPROXY = 10177, REQUEST_TARGET = 10266,
    PROTOCOLS_STR = 10318, REDIR_PROTOCOLS_STR = 10319, NOBODY = 44, UPLOAD = 46, POST = 47, FOLLOWLOCATION = 52, SSL_VERIFYPEER = 64,
    MAXREDIRS = 68, SSL_VERIFYHOST = 81, HTTPAUTH = 107, CONNECT_ONLY = 141, TIMEOUT_MS = 155, CONNECTTIMEOUT_MS = 156, PATH_AS_IS = 234,
    SUPPRESS_CONNECT_HEADERS = 265,
);
const NOPROGRESS: c_int = 43;
const NOSIGNAL: c_int = 99;
const ERRORBUFFER: c_int = 10010;
const WRITEDATA: c_int = 10001;
const READDATA: c_int = 10009;
const HTTPHEADER: c_int = 10023;
const HEADERDATA: c_int = 10029;
const XFERINFODATA: c_int = 10057;
const SEEKDATA: c_int = 10168;
const COPYPOSTFIELDS: c_int = 10165;
const MIMEPOST: c_int = 10269;
const WRITEFUNCTION: c_int = 20011;
const READFUNCTION: c_int = 20012;
const HEADERFUNCTION: c_int = 20079;
const SEEKFUNCTION: c_int = 20167;
const XFERINFOFUNCTION: c_int = 20219;
const INFILESIZE_LARGE: c_int = 30115;
const POSTFIELDSIZE_LARGE: c_int = 30120;

options!(
    EFFECTIVE_URL = 0x100001, PRIMARY_IP = 0x100020, RESPONSE_PORT = 0x200028, HTTP_VERSION = 0x20002E, SOCKET = 0x50002C, SIZE_DOWNLOAD = 0x600008,
    TOTAL_TIME = 0x600032, NAMELOOKUP_TIME = 0x600033, CONNECT_TIME = 0x600034, STARTTRANSFER_TIME = 0x600036, REDIRECT_TIME = 0x600037, APPCONNECT_TIME = 0x600038,
);
const COOKIES: c_int = 0x40001C;

pub const DIGEST: i64 = 2;
pub const OK: Code = 0;
pub const WRITE_ERROR: Code = 23;
pub const ABORTED: Code = 42;
pub const GOT_NOTHING: Code = 52;
const AGAIN: Code = 81;
pub const WS_TEXT: c_int = 1;
pub const WS_BINARY: c_int = 2;
pub const WS_CONT: c_int = 4;
pub const WS_CLOSE: c_int = 8;
pub const WS_PING: c_int = 16;
pub const WS_PONG: c_int = 64;

#[repr(C)]
struct Slist {
    data: *mut c_char,
    next: *mut Slist,
}

#[repr(C)]
struct Frame {
    age: c_int,
    flags: c_int,
    offset: i64,
    bytes_left: i64,
    len: size_t,
}

#[link(name = "curl")]
unsafe extern "C" {
    fn curl_global_init(flags: c_long) -> Code;
    fn curl_version() -> *const c_char;
    fn curl_easy_init() -> *mut c_void;
    fn curl_easy_cleanup(handle: *mut c_void);
    fn curl_easy_setopt(handle: *mut c_void, option: c_int, ...) -> Code;
    fn curl_easy_getinfo(handle: *mut c_void, info: c_int, ...) -> Code;
    fn curl_easy_perform(handle: *mut c_void) -> Code;
    fn curl_easy_strerror(code: Code) -> *const c_char;
    fn curl_slist_append(list: *mut Slist, text: *const c_char) -> *mut Slist;
    fn curl_slist_free_all(list: *mut Slist);
    fn curl_mime_init(handle: *mut c_void) -> *mut c_void;
    fn curl_mime_addpart(mime: *mut c_void) -> *mut c_void;
    fn curl_mime_free(mime: *mut c_void);
    fn curl_mime_name(part: *mut c_void, name: *const c_char) -> Code;
    fn curl_mime_data(part: *mut c_void, data: *const c_char, size: size_t) -> Code;
    fn curl_mime_filedata(part: *mut c_void, path: *const c_char) -> Code;
    fn curl_mime_type(part: *mut c_void, mime: *const c_char) -> Code;
    fn curl_ws_recv(handle: *mut c_void, buffer: *mut c_void, size: size_t, received: *mut size_t, frame: *mut *const Frame) -> Code;
    fn curl_ws_send(handle: *mut c_void, buffer: *const c_void, size: size_t, sent: *mut size_t, fragment: i64, flags: c_uint) -> Code;
}

/// What a transfer reports while it runs. Every method is called from inside `perform`.
pub trait Handler {
    fn header(&mut self, _line: &[u8]) {}
    /// Returns false to stop the transfer.
    fn body(&mut self, _data: &[u8]) -> bool {
        true
    }
    fn read(&mut self, _buffer: &mut [u8]) -> usize {
        0
    }
    fn rewind(&mut self, _offset: i64) -> bool {
        false
    }
    fn cancelled(&self) -> bool;
}

unsafe extern "C" fn on_header<H: Handler>(data: *const u8, size: size_t, count: size_t, user: *mut c_void) -> size_t {
    let (handler, line) = unsafe { (&mut *user.cast::<H>(), std::slice::from_raw_parts(data, size * count)) };
    handler.header(line);
    line.len()
}
unsafe extern "C" fn on_body<H: Handler>(data: *const u8, size: size_t, count: size_t, user: *mut c_void) -> size_t {
    if size * count == 0 {
        return 0;
    }
    let (handler, data) = unsafe { (&mut *user.cast::<H>(), std::slice::from_raw_parts(data, size * count)) };
    if handler.body(data) { data.len() } else { 0 }
}
unsafe extern "C" fn on_read<H: Handler>(buffer: *mut u8, size: size_t, count: size_t, user: *mut c_void) -> size_t {
    let (handler, buffer) = unsafe { (&mut *user.cast::<H>(), std::slice::from_raw_parts_mut(buffer, size * count)) };
    handler.read(buffer)
}
unsafe extern "C" fn on_seek<H: Handler>(user: *mut c_void, offset: i64, _origin: c_int) -> c_int {
    // libcurl only ever seeks from the start.
    if unsafe { &mut *user.cast::<H>() }.rewind(offset) { 0 } else { 1 }
}
unsafe extern "C" fn on_tick<H: Handler>(user: *mut c_void, _: i64, _: i64, _: i64, _: i64) -> c_int {
    c_int::from(unsafe { &*user.cast::<H>() }.cancelled())
}

pub fn init() {
    unsafe { curl_global_init(3) };
}

pub fn version() -> (u32, u32, u32) {
    let text = unsafe { CStr::from_ptr(curl_version()) }.to_string_lossy();
    let mut parts = text.split(['/', ' ', '-']).nth(1).unwrap_or("").split('.').map(|part| part.parse().unwrap_or(0));
    let mut next = || parts.next().unwrap_or(0);
    (next(), next(), next())
}

fn c_string(text: &str) -> Result<CString> {
    CString::new(text).map_err(|_| Fail::Curl(-1, "A request value contains a null character.".into()))
}

pub struct Part {
    pub name: String,
    pub mime: String,
    pub content: Content,
}

pub enum Content {
    Text(String),
    File(String),
}

/// A curl easy handle. It owns everything libcurl keeps a pointer to.
pub struct Easy {
    handle: *mut c_void,
    error: Box<[c_char; 256]>,
    lists: Vec<*mut Slist>,
    mime: *mut c_void,
}

impl Easy {
    pub fn new() -> Result<Easy> {
        let handle = unsafe { curl_easy_init() };
        if handle.is_null() {
            return Err(Fail::Curl(-1, "libcurl could not start.".into()));
        }
        let mut easy = Easy { handle, error: Box::new([0; 256]), lists: vec![], mime: std::ptr::null_mut() };
        unsafe { curl_easy_setopt(handle, ERRORBUFFER, easy.error.as_mut_ptr()) };
        easy.long(NOSIGNAL, 1)?;
        Ok(easy)
    }

    fn check(&self, code: Code) -> Result<()> {
        if code == OK { Ok(()) } else { Err(Fail::Curl(code.into(), format!("libcurl refused a setting: {}.", self.message(code)))) }
    }

    pub fn long(&self, option: c_int, value: i64) -> Result<()> {
        self.check(unsafe { curl_easy_setopt(self.handle, option, value as c_long) })
    }

    /// libcurl copies the text.
    pub fn text(&self, option: c_int, value: &str) -> Result<()> {
        let value = c_string(value)?;
        self.check(unsafe { curl_easy_setopt(self.handle, option, value.as_ptr()) })
    }

    pub fn headers(&mut self, lines: &[String]) -> Result<()> {
        let mut list = std::ptr::null_mut();
        for line in lines {
            let line = c_string(line)?;
            list = unsafe { curl_slist_append(list, line.as_ptr()) };
        }
        if !list.is_null() {
            self.lists.push(list);
            self.check(unsafe { curl_easy_setopt(self.handle, HTTPHEADER, list) })?;
        }
        Ok(())
    }

    pub fn post(&self, data: &[u8]) -> Result<()> {
        self.long(POST, 1)?;
        self.check(unsafe { curl_easy_setopt(self.handle, POSTFIELDSIZE_LARGE, data.len() as i64) })?;
        self.check(unsafe { curl_easy_setopt(self.handle, COPYPOSTFIELDS, data.as_ptr()) })
    }

    pub fn upload(&self, size: u64) -> Result<()> {
        self.long(UPLOAD, 1)?;
        self.check(unsafe { curl_easy_setopt(self.handle, INFILESIZE_LARGE, size as i64) })
    }

    /// Files are streamed from disk while they are sent.
    pub fn multipart(&mut self, parts: &[Part]) -> Result<()> {
        self.mime = unsafe { curl_mime_init(self.handle) };
        for part in parts {
            let item = unsafe { curl_mime_addpart(self.mime) };
            let name = c_string(&part.name)?;
            self.check(unsafe { curl_mime_name(item, name.as_ptr()) })?;
            match &part.content {
                Content::File(path) => {
                    let place = c_string(path)?;
                    if unsafe { curl_mime_filedata(item, place.as_ptr()) } != OK {
                        return Err(Fail::Curl(-1, format!("Could not read {path}")));
                    }
                }
                Content::Text(text) => self.check(unsafe { curl_mime_data(item, text.as_ptr().cast(), text.len()) })?,
            }
            if !part.mime.is_empty() {
                let mime = c_string(&part.mime)?;
                self.check(unsafe { curl_mime_type(item, mime.as_ptr()) })?;
            }
        }
        self.check(unsafe { curl_easy_setopt(self.handle, MIMEPOST, self.mime) })
    }

    pub fn perform<H: Handler>(&self, handler: &mut H) -> Code {
        let user: *mut c_void = std::ptr::from_mut(handler).cast();
        unsafe {
            for (function, data) in [(WRITEFUNCTION, WRITEDATA), (HEADERFUNCTION, HEADERDATA), (READFUNCTION, READDATA), (SEEKFUNCTION, SEEKDATA), (XFERINFOFUNCTION, XFERINFODATA)] {
                let call: *const c_void = match function {
                    WRITEFUNCTION => on_body::<H> as *const c_void,
                    HEADERFUNCTION => on_header::<H> as *const c_void,
                    READFUNCTION => on_read::<H> as *const c_void,
                    SEEKFUNCTION => on_seek::<H> as *const c_void,
                    _ => on_tick::<H> as *const c_void,
                };
                curl_easy_setopt(self.handle, function, call);
                curl_easy_setopt(self.handle, data, user);
            }
            curl_easy_setopt(self.handle, NOPROGRESS, 0 as c_long);
            curl_easy_perform(self.handle)
        }
    }

    pub fn message(&self, code: Code) -> String {
        let detail = unsafe { CStr::from_ptr(self.error.as_ptr()) }.to_string_lossy();
        if detail.is_empty() { unsafe { CStr::from_ptr(curl_easy_strerror(code)) }.to_string_lossy().into_owned() } else { detail.into_owned() }
    }

    pub fn info_text(&self, info: c_int) -> String {
        let mut out: *const c_char = std::ptr::null();
        let code = unsafe { curl_easy_getinfo(self.handle, info, &mut out) };
        if code != OK || out.is_null() { String::new() } else { unsafe { CStr::from_ptr(out) }.to_string_lossy().into_owned() }
    }

    pub fn info(&self, info: c_int) -> i64 {
        if info == SOCKET {
            let mut out: c_int = -1;
            unsafe { curl_easy_getinfo(self.handle, info, &mut out) };
            return out.into();
        }
        // long and curl_off_t are both 64 bits wide on the systems this runs on; zero covers the rest.
        let mut out: i64 = 0;
        if unsafe { curl_easy_getinfo(self.handle, info, &mut out) } == OK { out } else { 0 }
    }

    pub fn cookies(&self) -> Vec<String> {
        let mut list: *mut Slist = std::ptr::null_mut();
        unsafe { curl_easy_getinfo(self.handle, COOKIES, &mut list) };
        let (mut out, mut at) = (vec![], list);
        while let Some(node) = unsafe { at.as_ref() } {
            out.push(unsafe { CStr::from_ptr(node.data) }.to_string_lossy().into_owned());
            at = node.next;
        }
        unsafe { curl_slist_free_all(list) };
        out
    }

    /// One chunk as (flags, data, last), or None when nothing is waiting.
    pub fn ws_receive(&self) -> Result<Option<(c_int, Vec<u8>, bool)>> {
        let (mut buffer, mut size, mut frame) = (vec![0u8; 65536], 0, std::ptr::null());
        let code = unsafe { curl_ws_recv(self.handle, buffer.as_mut_ptr().cast(), buffer.len(), &mut size, &mut frame) };
        if code == AGAIN {
            return Ok(None);
        }
        let Some(frame) = (code == OK).then_some(unsafe { frame.as_ref() }).flatten() else {
            return Err(Fail::Curl(code.into(), self.message(code)));
        };
        buffer.truncate(size);
        Ok(Some((frame.flags, buffer, frame.bytes_left == 0)))
    }

    pub fn ws_send(&self, data: &[u8], flags: c_int) -> Result<()> {
        let mut done = 0;
        loop {
            let mut sent = 0;
            let code = unsafe { curl_ws_send(self.handle, data[done..].as_ptr().cast(), data.len() - done, &mut sent, 0, flags as c_uint) };
            done += sent;
            if code == AGAIN {
                let mut wait = libc::pollfd { fd: self.info(SOCKET) as c_int, events: libc::POLLOUT, revents: 0 };
                unsafe { libc::poll(&mut wait, 1, 5000) };
            } else if code != OK {
                return Err(Fail::Curl(code.into(), self.message(code)));
            } else if done >= data.len() {
                return Ok(());
            }
        }
    }
}

impl Drop for Easy {
    fn drop(&mut self) {
        unsafe {
            curl_easy_cleanup(self.handle);
            curl_mime_free(self.mime);
            for list in &self.lists {
                curl_slist_free_all(*list);
            }
        }
    }
}
