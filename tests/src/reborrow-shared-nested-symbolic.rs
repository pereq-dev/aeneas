//@ [!lean] skip
// Before a `match`, the shared values borrowed from the input abstractions are
// reborrowed (`InterpJoin.reborrow_ashared_loans`). When the shared value is a
// symbolic value containing borrows (`&Option<&u32>`) the copy used to be a
// fresh symbolic value without projectors: expanding its borrows lost the
// loans ("Unreachable" in `lookup_loan`).

pub fn deref_opt(p: &Option<&u32>) -> u32 {
    match p {
        Some(y) => **y,
        None => 0,
    }
}

pub fn copy_opt<'a>(p: &Option<&'a u32>) -> Option<&'a u32> {
    match p {
        Some(y) => Some(*y),
        None => None,
    }
}

pub struct L<'a> {
    x: &'a u32,
}

pub enum NT<'a> {
    Leaf(L<'a>),
    Empty,
}

pub fn leaf_val(n: &NT) -> u32 {
    match n {
        NT::Leaf(l) => *l.x,
        NT::Empty => 0,
    }
}
