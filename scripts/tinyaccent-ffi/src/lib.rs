//! tinyAccent behind four C functions (include/tinyaccent.h).
use std::ffi::{c_char, CStr, CString};
use tinyaccent::{Accentuator, Options};

pub struct TinyAccent {
    acc: Accentuator,
    opts: Options,
}

/// The model's bytes (a .tacc file) to an accentuator, or null if they aren't a model. The bytes are copied.
#[no_mangle]
pub unsafe extern "C" fn tinyaccent_new(model: *const u8, len: usize) -> *mut TinyAccent {
    if model.is_null() {
        return std::ptr::null_mut();
    }
    let bytes = std::slice::from_raw_parts(model, len);
    match Accentuator::from_bytes(bytes) {
        Ok(acc) => {
            // every word of one vowel stressed too, as the text HolosTTS was trained on (ukrainian-word-stress);
            // the text itself (apostrophes included) otherwise unchanged
            let opts = Options { mark_monosyllables: true, ..Options::default() };
            Box::into_raw(Box::new(TinyAccent { acc, opts }))
        }
        Err(_) => std::ptr::null_mut(),
    }
}

/// UTF-8 text in, the same text with U+0301 after each stressed vowel out (free it with tinyaccent_string_free).
/// Null for null arguments or text that isn't UTF-8.
#[no_mangle]
pub unsafe extern "C" fn tinyaccent_accentuate(ta: *const TinyAccent, text: *const c_char) -> *mut c_char {
    if ta.is_null() || text.is_null() {
        return std::ptr::null_mut();
    }
    let Ok(text) = CStr::from_ptr(text).to_str() else { return std::ptr::null_mut() };
    let ta = &*ta;
    match CString::new(ta.acc.accentuate(text, &ta.opts)) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyaccent_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

#[no_mangle]
pub unsafe extern "C" fn tinyaccent_free(ta: *mut TinyAccent) {
    if !ta.is_null() {
        drop(Box::from_raw(ta));
    }
}
