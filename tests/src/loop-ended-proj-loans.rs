//@ [!lean] skip
//! A call to `iter.next()` on a temporary iterator before a loop: the region
//! abstraction introduced for the call contains an ended ignored mutable
//! borrow whose given back value is an ended loan projector. The fixed point
//! of the loop contains this abstraction, and matching it with itself used to
//! fail ("Could not match the contexts"). See openmls
//! `PublicGroupDiff::apply_proposals`.

pub fn next_then_loop(q: &Vec<u32>) -> (u32, Option<u32>) {
    let mut n = 0;
    let first = q.iter().next().copied();
    for x in q.iter() {
        n = *x;
    }
    (n, first)
}

pub struct Queue {
    pub refs: Vec<u32>,
}

impl Queue {
    pub fn filtered(&self, t: u32) -> impl Iterator<Item = &u32> {
        self.refs.iter().filter(move |&r| *r != t)
    }
}

pub fn filtered_next_then_loop(q: &Queue) -> (u32, Option<u32>) {
    let mut n = 0;
    let first = q.filtered(0).next().and_then(|x| Some(*x));
    for x in q.filtered(1) {
        n += *x;
    }
    (n, first)
}
