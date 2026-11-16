//@ [!lean] skip
//! A loop whose body uses `&self`, where `self : &Diff<'a>` contains a
//! reference: the loop fixed point contains a region abstraction with a shared
//! loan whose shared value contains a shared borrow. This used to fail with
//! "Joining region abstractions containing shared loans whose shared value
//! contains borrows is not supported yet", then with "Could not match the
//! contexts".

pub struct Tree {
    pub x: Vec<u32>,
}

pub struct Diff<'a> {
    pub t: &'a Tree,
    pub n: Vec<u32>,
}

pub struct P {
    pub s: u32,
}

impl P {
    pub fn s(&self) -> &u32 {
        &self.s
    }
}

impl<'a> Diff<'a> {
    pub fn pos(&self, x: u32) -> Result<usize, ()> {
        if x as usize >= self.t.x.len() { Err(()) } else { Ok(x as usize) }
    }

    pub fn f(&self, invited: Vec<(u32, u32)>, plain: Option<&[P]>, k: &[u32]) -> Result<Vec<u32>, ()> {
        let mut out = vec![];
        for (i, j) in invited {
            let p = self.pos(i).map_err(|_| ())?;
            let ps = if let Some(pp) = plain {
                Some(pp.get(p).map(|q| q.s()).ok_or(())?)
            } else {
                None
            };
            let c = j.wrapping_add(k.len() as u32).wrapping_add(ps.map_or(0, |v| *v));
            out.push(c);
        }
        Ok(out)
    }
}
