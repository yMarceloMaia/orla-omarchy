"""A small ctypes binding to the system libcurl: one transfer, or one WebSocket."""
import ctypes
import ctypes.util
import os
import select
from ctypes import CFUNCTYPE, POINTER, byref, c_char_p, c_int, c_long, c_longlong, c_size_t, c_uint, c_void_p

OPT = dict(
    WRITEDATA=10001, URL=10002, PROXY=10004, USERPWD=10005, READDATA=10009, ERRORBUFFER=10010,
    WRITEFUNCTION=20011, READFUNCTION=20012, POSTFIELDS=10015, USERAGENT=10018, HTTPHEADER=10023,
    SSLCERT=10025, KEYPASSWD=10026, COOKIEFILE=10031, CUSTOMREQUEST=10036, NOPROGRESS=43, NOBODY=44,
    UPLOAD=46, POST=47, FOLLOWLOCATION=52, SSL_VERIFYPEER=64, CAINFO=10065, MAXREDIRS=68,
    HEADERFUNCTION=20079, SSL_VERIFYHOST=81, SSLKEY=10087, NOSIGNAL=99, ACCEPT_ENCODING=10102,
    HTTPAUTH=107, INFILESIZE_LARGE=30115, POSTFIELDSIZE_LARGE=30120, COOKIELIST=10135, CONNECT_ONLY=141,
    TIMEOUT_MS=155, CONNECTTIMEOUT_MS=156, SEEKFUNCTION=20167, NOPROXY=10177, XFERINFOFUNCTION=20219,
    PATH_AS_IS=234, SUPPRESS_CONNECT_HEADERS=265, REQUEST_TARGET=10266, MIMEPOST=10269,
    PROTOCOLS_STR=10318, REDIR_PROTOCOLS_STR=10319,
)
INFO = dict(
    EFFECTIVE_URL=0x100001, RESPONSE_CODE=0x200002, SIZE_DOWNLOAD_T=0x600008, COOKIELIST=0x40001C,
    PRIMARY_IP=0x100020, PRIMARY_PORT=0x200028, ACTIVESOCKET=0x50002C, HTTP_VERSION=0x20002E,
    TOTAL_TIME_T=0x600032, NAMELOOKUP_TIME_T=0x600033, CONNECT_TIME_T=0x600034,
    STARTTRANSFER_TIME_T=0x600036, REDIRECT_TIME_T=0x600037, APPCONNECT_TIME_T=0x600038,
)
BASIC, DIGEST = 1, 2
WS_TEXT, WS_BINARY, WS_CONT, WS_CLOSE, WS_PING, WS_PONG = 1, 2, 4, 8, 16, 64
OK, WRITE_ERROR, TIMED_OUT, ABORTED, AGAIN = 0, 23, 28, 42, 81
HTTP_VERSIONS = {1: "HTTP/1.0", 2: "HTTP/1.1", 3: "HTTP/2", 30: "HTTP/3"}

DATA_CB = CFUNCTYPE(c_size_t, c_void_p, c_size_t, c_size_t, c_void_p)
SEEK_CB = CFUNCTYPE(c_int, c_void_p, c_longlong, c_int)
XFER_CB = CFUNCTYPE(c_int, c_void_p, c_longlong, c_longlong, c_longlong, c_longlong)


class Slist(ctypes.Structure):
    pass


Slist._fields_ = [("data", c_char_p), ("next", POINTER(Slist))]


class Frame(ctypes.Structure):
    _fields_ = [("age", c_int), ("flags", c_int), ("offset", c_longlong), ("bytesleft", c_longlong), ("len", c_size_t)]


class CurlError(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


_lib = None


def lib():
    global _lib
    if _lib:
        return _lib
    name = ctypes.util.find_library("curl") or "libcurl.so.4"
    try:
        c = ctypes.CDLL(name)
    except OSError:
        raise CurlError(-1, "libcurl was not found. Install curl to send requests.") from None
    c.curl_global_init.argtypes = [c_long]
    c.curl_easy_init.restype = c_void_p
    c.curl_easy_perform.argtypes = c.curl_easy_cleanup.argtypes = [c_void_p]
    c.curl_easy_strerror.argtypes, c.curl_easy_strerror.restype = [c_int], c_char_p
    c.curl_slist_append.argtypes, c.curl_slist_append.restype = [c_void_p, c_char_p], c_void_p
    c.curl_slist_free_all.argtypes = [c_void_p]
    c.curl_version.restype = c_char_p
    # Both functions are variadic: only the fixed arguments are declared, the rest are passed as explicit C types.
    c.curl_easy_setopt.argtypes = c.curl_easy_getinfo.argtypes = [c_void_p, c_int]
    c.curl_mime_init.argtypes, c.curl_mime_init.restype = [c_void_p], c_void_p
    c.curl_mime_addpart.argtypes, c.curl_mime_addpart.restype = [c_void_p], c_void_p
    c.curl_mime_free.argtypes = [c_void_p]
    c.curl_mime_data.argtypes = [c_void_p, c_char_p, c_size_t]
    for each in ("name", "filedata", "type", "filename"):
        getattr(c, "curl_mime_" + each).argtypes = [c_void_p, c_char_p]
    if hasattr(c, "curl_ws_recv"):
        c.curl_ws_recv.argtypes = [c_void_p, c_void_p, c_size_t, POINTER(c_size_t), POINTER(POINTER(Frame))]
        c.curl_ws_send.argtypes = [c_void_p, c_void_p, c_size_t, POINTER(c_size_t), c_longlong, c_uint]
    c.curl_global_init(3)
    _lib = c
    return c


def version():
    text = lib().curl_version().decode().split()[0].partition("/")[2]
    return tuple(int(part) for part in text.split("-")[0].split(".")[:3])


class Easy:
    """A curl easy handle. Callbacks and buffers live as long as the handle does."""

    def __init__(self):
        self.c = lib()
        self.handle = self.c.curl_easy_init()
        self.error = ctypes.create_string_buffer(256)
        self.keep, self.lists, self.mime = [], [], None
        self.set("ERRORBUFFER", self.error)
        self.set("NOSIGNAL", 1)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.c.curl_easy_cleanup(self.handle)
        if self.mime:
            self.c.curl_mime_free(self.mime)
        for each in self.lists:
            self.c.curl_slist_free_all(each)

    def set(self, name, value):
        option = OPT[name]
        if option >= 30000:
            value = c_longlong(value)
        elif option < 10000:
            value = c_long(value)
        elif isinstance(value, str):
            value = value.encode()
            if b"\0" in value:
                raise CurlError(-1, "A request value contains a null character.")
            value = c_char_p(value)
        elif isinstance(value, bytes):
            self.keep.append(value)
            value = c_char_p(value)
        elif isinstance(value, int):
            value = c_void_p(value)
        else:
            self.keep.append(value)
        code = self.c.curl_easy_setopt(self.handle, option, value)
        if code:
            raise CurlError(code, f"libcurl does not support {name.replace('_', ' ').lower()}.")

    def headers(self, lines):
        head = None
        for line in lines:
            head = self.c.curl_slist_append(head, line.encode("utf-8"))
        if head:
            self.lists.append(head)
            self.set("HTTPHEADER", head)

    def multipart(self, parts):
        """Parts are dicts with a name and either a value or a file, which libcurl streams from disk."""
        self.mime = self.c.curl_mime_init(self.handle)
        for part in parts:
            item = self.c.curl_mime_addpart(self.mime)
            self.c.curl_mime_name(item, part["name"].encode())
            if part.get("file"):
                if self.c.curl_mime_filedata(item, os.fsencode(part["file"])):
                    raise CurlError(-1, "Could not read " + part["file"])
            else:
                data = part.get("value", "").encode()
                self.c.curl_mime_data(item, data, len(data))
            if part.get("type"):
                self.c.curl_mime_type(item, part["type"].encode())
        self.set("MIMEPOST", self.mime)

    def on_data(self, name, handler):
        """The handler returns False to stop the transfer."""
        def call(pointer, size, count, _):
            data = ctypes.string_at(pointer, size * count)
            return len(data) if handler(data) is not False else 0
        self.set(name, DATA_CB(call))

    def upload(self, stream, size):
        def read(pointer, each, count, _):
            data = stream.read(each * count)
            ctypes.memmove(pointer, data, len(data))
            return len(data)

        def seek(_, offset, origin):
            stream.seek(offset, origin)
            return 0
        self.set("UPLOAD", 1)
        self.set("INFILESIZE_LARGE", size)
        self.set("READFUNCTION", DATA_CB(read))
        self.set("SEEKFUNCTION", SEEK_CB(seek))

    def on_tick(self, handler):
        self.set("NOPROGRESS", 0)
        self.set("XFERINFOFUNCTION", XFER_CB(lambda *_: 1 if handler() else 0))

    def perform(self):
        return self.c.curl_easy_perform(self.handle)

    def message(self, code):
        return self.error.value.decode(errors="replace") or self.c.curl_easy_strerror(code).decode()

    def info(self, name):
        key = INFO[name]
        kind = key & 0xF00000
        out = {0x100000: c_char_p, 0x200000: c_long, 0x400000: c_void_p, 0x500000: c_int, 0x600000: c_longlong}[kind]()
        if self.c.curl_easy_getinfo(self.handle, key, byref(out)):
            return None
        if kind == 0x100000:
            return (out.value or b"").decode(errors="replace")
        if kind != 0x400000:
            return out.value
        values, node = [], ctypes.cast(out, POINTER(Slist))
        while node:
            values.append(node.contents.data.decode(errors="replace"))
            node = node.contents.next
        self.c.curl_slist_free_all(out)
        return values

    def ws_receive(self):
        """One chunk as (flags, data, last), or None when nothing is waiting."""
        buffer, size, frame = ctypes.create_string_buffer(65536), c_size_t(), POINTER(Frame)()
        code = self.c.curl_ws_recv(self.handle, buffer, len(buffer), byref(size), byref(frame))
        if code == AGAIN:
            return None
        if code:
            raise CurlError(code, self.message(code))
        meta = frame.contents
        return meta.flags, buffer.raw[:size.value], meta.bytesleft == 0

    def ws_send(self, data, flags=WS_TEXT):
        sent = c_size_t()
        view = ctypes.create_string_buffer(data, len(data) or 1)
        done = 0
        while True:
            code = self.c.curl_ws_send(self.handle, ctypes.addressof(view) + done, len(data) - done, byref(sent), 0, flags)
            done += sent.value
            if code == AGAIN:
                select.select([], [self.info("ACTIVESOCKET")], [], 5)
            elif code:
                raise CurlError(code, self.message(code))
            if code == OK and done >= len(data):
                return
