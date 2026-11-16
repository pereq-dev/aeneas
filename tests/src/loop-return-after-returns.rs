//@ [!lean] skip
// A loop containing an early return (`?`) and a break, followed by statements
// which themselves contain returns (in the branches of an `if`): the loop
// prepass moves these statements inside the loop, and must replace their
// returns with breaks (this used to lead to "Unexpected return").

fn check_one(y: u32) -> Result<(), u32> {
    if y == 0 { Err(0) } else { Ok(()) }
}

fn cond(x: u32) -> bool {
    x == 1
}

pub struct S {
    v: Vec<u32>,
    w: Vec<u32>,
}

impl S {
    pub fn check(&self, x: u32) -> Result<(), u32> {
        for y in &self.v {
            check_one(*y)?;
        }
        if self.w.iter().any(|z| *z == x) {
            return Err(1);
        }
        if !self.w.is_empty() && !self.w.contains(&x) {
            return Err(2);
        }
        if self.w.iter().any(|z| cond(*z)) {
            return Err(3);
        }
        Ok(())
    }
}
