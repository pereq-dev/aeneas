//@ [!lean] skip
//! Joining the results of a loop with an early return, of type
//! `Result<CB<'a, 'b>, u32>` where `'a` only appears in shared borrows (here,
//! in a `PhantomData<&'a ()>`) and `'b` in a mutable borrow. The join
//! introduces one region abstraction per region; the abstraction for `'a`
//! used to get a continuation taking a loan projector as input (because the
//! *type* contains mutable borrows, in another region), which no output could
//! bind after the reduce: this failed with "Internal error" (markers remaining
//! after the collapse). See openmls `CommitBuilder::propose_psks`.

use std::marker::PhantomData;

pub struct Group {
    pub x: u32,
}

pub struct CB<'a, 'b> {
    group: &'b mut Group,
    own: Vec<u32>,
    pd: PhantomData<&'a ()>,
}

impl<'a, 'b> CB<'a, 'b> {
    pub fn propose(mut self, ids: Vec<u32>) -> Result<Self, u32> {
        for id in ids {
            if id == 3 {
                return Err(id);
            }
            self.own.push(id);
        }
        Ok(self)
    }
}

pub struct CB2<'a, 'b> {
    group: &'b mut Group,
    own: Vec<u32>,
    r: &'a u32,
}

impl<'a, 'b> CB2<'a, 'b> {
    pub fn propose(mut self, ids: Vec<u32>) -> Result<Self, u32> {
        for id in ids {
            if id == *self.r {
                return Err(id);
            }
            self.own.push(id);
        }
        Ok(self)
    }
}
