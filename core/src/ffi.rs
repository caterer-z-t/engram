//! The C functions declared in include/lueur_core.h.

use std::ffi::c_char;
use std::ffi::CStr;
use std::ffi::CString;
use std::panic::catch_unwind;
use std::panic::AssertUnwindSafe;

use serde_json::json;
use serde_json::Value;

use crate::Engine;
use crate::Error;
use crate::Result;

/// # Safety
/// `s` must be null or a valid C string that outlives the returned value.
unsafe fn read<'a>(s: *const c_char) -> Result<&'a str> {
    if s.is_null() {
        return Err(Error::input("null string"));
    }
    CStr::from_ptr(s).to_str().map_err(|e| Error::input(e.to_string()))
}

/// # Safety
/// `language` must be a valid C string.
#[no_mangle]
pub unsafe extern "C" fn lueur_new(language: *const c_char) -> *mut Engine {
    match read(language).and_then(Engine::new) {
        Ok(engine) => Box::into_raw(Box::new(engine)),
        Err(_) => std::ptr::null_mut(),
    }
}

/// # Safety
/// `engine` must come from `lueur_new` and not be used afterwards.
#[no_mangle]
pub unsafe extern "C" fn lueur_free(engine: *mut Engine) {
    if !engine.is_null() {
        drop(Box::from_raw(engine));
    }
}

/// # Safety
/// `engine` must come from `lueur_new`; `op` and `json` must be valid C strings.
#[no_mangle]
pub unsafe extern "C" fn lueur_call(
    engine: *const Engine,
    op: *const c_char,
    json: *const c_char,
) -> *mut c_char {
    let run = || -> Result<Value> {
        let engine = engine.as_ref().ok_or_else(|| Error::input("null engine"))?;
        let args = serde_json::from_str(read(json)?).map_err(|e| Error::input(e.to_string()))?;
        engine.call(read(op)?, &args)
    };
    // A panic must not unwind into Swift.
    let result = catch_unwind(AssertUnwindSafe(run)).unwrap_or_else(|_| {
        Err(Error {
            message: "The card engine hit an internal error. Restart the app.".into(),
            kind: "Panic".into(),
        })
    });
    let out = match result {
        Ok(value) => json!({ "ok": value }),
        Err(e) => json!({ "error": e.message, "kind": e.kind }),
    };
    // serde_json escapes control characters, so there is never an inner nul.
    CString::new(out.to_string()).unwrap().into_raw()
}

/// # Safety
/// `s` must come from `lueur_call` and not be used afterwards.
#[no_mangle]
pub unsafe extern "C" fn lueur_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}
