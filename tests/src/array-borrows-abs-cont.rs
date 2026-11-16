//@ [!lean] skip
// After the join, the continuation of the region abstraction of `Box::new`
// contains a pattern over its input, an array of shared borrows: the
// translation crashed (`Failure "Unreachable"` in `ty_as_adt`: pure arrays
// can't be destructured).
pub struct C(u32);

pub struct S {
    leaf: Option<C>,
}

pub fn box_array_join(s: &S, d: &C) -> usize {
    let b = if let Some(c) = &s.leaf {
        Box::new([c])
    } else {
        Box::new([d])
    };
    b.len()
}
