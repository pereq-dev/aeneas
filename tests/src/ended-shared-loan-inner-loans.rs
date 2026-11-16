//@ [!lean] skip
//! Reborrowing a part of a shared value returned by a function call, then
//! letting the returned reference die: the region abstraction of the call
//! holds an ended shared loan whose shared value contains the (live) inner
//! shared loan of the reborrow. This used to fail at the next join with "Not
//! implemented yet" (`InterpMatchCtxs.compute_abs_borrows_loans_maps`). See
//! openmls `PublicGroupDiff::apply_self_remove_proposals`.

pub enum Sender {
    Member(u32),
    External,
}

pub fn sender(s: &Sender) -> &Sender {
    s
}

pub fn join_after_reborrow(s: &Sender) -> u32 {
    let mut b = 0;
    let Sender::Member(removed) = sender(s) else {
        return 0;
    };
    if *removed == 3 {
        b = 1;
    }
    b + *removed
}

pub struct QueuedProposal {
    pub sender: Sender,
}

impl QueuedProposal {
    pub fn sender(&self) -> &Sender {
        &self.sender
    }
}

pub struct Tree {
    pub x: Vec<u32>,
}

impl Tree {
    pub fn blank(&mut self, i: u32) {
        self.x.push(i)
    }
}

pub fn loop_reborrow(
    t: &mut Tree,
    q: &Vec<QueuedProposal>,
    own: Option<u32>,
) -> Result<bool, u32> {
    let mut self_removed = false;
    for qp in q.iter() {
        let Sender::Member(removed) = qp.sender() else {
            return Err(0);
        };
        if Some(*removed) == own {
            self_removed = true;
        }
        t.blank(*removed);
    }
    Ok(self_removed)
}
