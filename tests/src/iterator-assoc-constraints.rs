//@ [!lean] skip
//@ [lean] aeneas-args=-core-models-lib
//@ [lean] subdir=CoreModelsLib
//! Methods of `Iterator` whose signatures carry equality constraints on
//! associated types (`cloned`, `copied`: `Self: Iterator<Item = &T>`;
//! `unzip`: `Self: Iterator<Item = (A, B)>`; `try_for_each`:
//! `R: Try<Output = ()>`) must not prevent the translation of the trait.

pub fn sum_cloned(v: &[u32]) -> u32 {
    let mut s = 0;
    for x in v.iter().cloned() {
        s += x;
    }
    s
}

pub fn first_copied(v: &[u32]) -> Option<u32> {
    v.iter().copied().next()
}

pub fn split(v: Vec<(u32, u64)>) -> (Vec<u32>, Vec<u64>) {
    v.into_iter().unzip()
}

pub fn next_generic<I: Iterator<Item = u32>>(it: &mut I) -> Option<u32> {
    it.next()
}
