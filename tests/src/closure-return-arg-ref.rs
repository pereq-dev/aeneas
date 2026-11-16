//@ [!lean] skip
//! Closures returning shared borrows derived from their *arguments*.
//!
//! Charon gives distinct regions to the input and output borrows of the
//! generated `call`/`call_mut`/`call_once` methods, without any outlives
//! constraint between them (e.g. `fn call_once<'_0, '_1>(.., (&'_0 Leaf,)) ->
//! &'_1 u32`). Synthesizing the backward function of the output region used to
//! fail with "Can't end abstraction .. as it is set as non-endable". As those
//! region groups only contain shared borrows, their backward functions are
//! filtered anyway: we don't synthesize them anymore.

pub struct Leaf {
    pub cred: u32,
    pub other: u64,
}

impl Leaf {
    pub fn cred(&self) -> &u32 {
        &self.cred
    }
}

pub enum Node {
    Leaf(Leaf),
    Parent(u64),
}

/// `FnOnce` closure returning a borrow of its argument.
pub fn map_cred(o: Option<&Leaf>) -> Option<&u32> {
    o.map(|l| l.cred())
}

/// `FnMut` closure returning an `Option` of a borrow of its argument.
pub fn first_leaf(v: &[Node]) -> Option<&Leaf> {
    v.iter()
        .filter_map(|n| match n {
            Node::Leaf(l) => Some(l),
            Node::Parent(_) => None,
        })
        .next()
}

/// `FnMut` closure returning a pair containing a borrow of its argument.
pub fn with_index(v: &[Leaf]) -> Option<(usize, &u32)> {
    v.iter().enumerate().map(|(i, l)| (i, &l.cred)).next()
}
