//@ [!lean] skip
// The region of the output of `x.req()` ends in the `None` branch (the
// abstraction became useless) but not in the `Some` branch: the join kept the
// abstraction with markers, which the collapse couldn't eliminate.

#[derive(Clone)]
pub struct R(Vec<u32>);

pub struct X {
    r: Option<R>,
}

impl X {
    pub fn req(&self) -> Option<&R> {
        self.r.as_ref()
    }
}

pub struct C {
    rs: Vec<R>,
    ex: Vec<u16>,
}

impl C {
    pub fn add(&mut self, x: &X) {
        if let Some(r) = x.req() {
            self.rs.push(r.clone());
        }
        self.ex.push(0);
    }
}
