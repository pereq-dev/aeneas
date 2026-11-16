//@ [!lean] skip
// The join after `if self.get_a(i)?.is_none() { .. }` keeps, unmerged, the
// region abstractions of the output of the first `get_a` (they are the same in
// both branches, but some of their borrows were ended since before the `if`),
// while the contexts of the branches are reduced (these abstractions get
// merged) before being matched with the joined context: the match used to fail
// ("Could not match the contexts"). We now reduce the joined context as well.
pub struct T {
    a: Vec<Option<u32>>,
    b: Vec<Option<u32>>,
}

pub enum E {
    A,
    B,
}

fn log(x: &u32) {}

impl T {
    fn get_a(&self, i: usize) -> Result<Option<&u32>, E> {
        Ok(self.a.get(i).ok_or(E::A)?.as_ref())
    }

    fn get_b(&self, i: usize) -> Result<Option<&u32>, E> {
        Ok(self.b.get(i).ok_or(E::A)?.as_ref())
    }

    fn derive(&mut self, v: Vec<usize>) -> Result<(), E> {
        Ok(())
    }

    pub fn init(&mut self, i: usize, b: bool) -> Result<(), E> {
        if b {
            log(&0);
        }
        if self.get_a(i)?.is_some() && self.get_b(i)?.is_some() {
            if b {
                log(&1);
            }
            return Ok(());
        }
        if self.get_a(i)?.is_none() {
            let v = vec![i];
            if b {
                log(&2);
            }
            self.derive(v)?;
        }
        if b {
            log(&3);
        }
        self.a[i] = Some(0);
        Ok(())
    }
}
