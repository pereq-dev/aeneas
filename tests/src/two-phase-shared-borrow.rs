//@ [!lean] skip
// A shared borrow of a value containing a reserved (two-phase) borrow:
// `self.diff.compute(*self.ctx())` reserves `self.diff`, then borrows `*self`.
// The shared value then contains a shared loan, which the borrow projector
// didn't expect.

pub struct D<'a> {
    t: &'a Vec<u32>,
    v: Vec<u32>,
}

impl<'a> D<'a> {
    pub fn compute(&mut self, c: u32) -> u32 {
        self.v.push(c);
        c + (self.t.len() as u32)
    }
}

pub struct G<'a> {
    diff: D<'a>,
    ctx: u32,
}

impl<'a> G<'a> {
    pub fn ctx(&self) -> &u32 {
        &self.ctx
    }

    pub fn update(&mut self) -> u32 {
        let x = self.diff.compute(*self.ctx());
        self.ctx += 1;
        x
    }
}
