//@ [!lean] skip
//! Joins where a symbolic value is projected over all its regions by one region
//! abstraction on one side, and by several region abstractions (each owning a
//! subset of its regions) on the other side. This used to fail with an internal
//! error in `InterpReduceCollapse.ml` (markers remaining after a collapse) or
//! `InterpAbs.ml` (merging projections which are not marked with complementary
//! markers).

pub struct AddP<'a> {
    pub add: &'a u32,
}

/// The type of the iterator is `FilterMap<Iter<'a, u32>, {closure}<'a, 'a>>`,
/// but [Iterator::next] instantiates the two region parameters of the closure
/// with different regions.
pub fn adds(v: &Vec<u32>) -> impl Iterator<Item = AddP<'_>> {
    v.iter().filter_map(|p| Some(AddP { add: p }))
}

pub fn check(x: &u32) -> Result<(), ()> {
    if *x == 0 { Err(()) } else { Ok(()) }
}

pub fn validate(v: &Vec<u32>) -> Result<(), ()> {
    for a in adds(v) {
        check(a.add)?;
    }
    Ok(())
}

pub fn sum(v: &Vec<u32>) -> u32 {
    let mut n = 0u32;
    for a in adds(v) {
        n = n.wrapping_add(*a.add);
    }
    n
}

pub struct T {
    pub epoch: u64,
    pub s: u32,
    pub leaves: Vec<u32>,
}

/// Returning a value with several regions from inside a loop.
pub fn find(v: &Vec<T>, epoch: u64) -> Option<(&u32, &[u32])> {
    for t in v.iter() {
        if t.epoch == epoch {
            return Some((&t.s, &t.leaves));
        }
    }
    None
}
