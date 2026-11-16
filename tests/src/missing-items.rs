//@ [!lean] skip
//@ [lean] known-failure
//@ charon-args=--exclude=crate::excluded
// A body calling a function which is not in the crate (here, because of
// `--exclude`) is ignored with an error naming the missing function (it used to
// trigger an internal error).

pub fn excluded(x: u32) -> u32 {
    x + 1
}

pub fn call_excluded(x: u32) -> u32 {
    excluded(x)
}
