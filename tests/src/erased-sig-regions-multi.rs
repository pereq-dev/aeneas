//@ [!lean] skip
// Erased regions in signatures with several region parameters: we use the
// region parameter of the inputs which is outlived by all the others.

pub struct N(Vec<Option<u32>>);

pub struct D<'a> {
    n: &'a N,
}

impl<'a> D<'a> {
    // fn nodes<'a, 'b>(&'b D<'a>) -> Flatten<Iter<'a, ..>, &'_ .., ..>
    // with 'a: 'b: we use 'b
    pub fn nodes(&self) -> impl Iterator<Item = &u32> {
        self.n.0.iter().flatten()
    }

    // The impl region does not appear in the inputs: we use 'b
    pub fn raw_nodes<'b>(n: &'b N) -> impl Iterator<Item = &'b u32> {
        n.0.iter().flatten()
    }
}

pub fn first(d: &D) -> Option<u32> {
    let mut it = d.nodes();
    match it.next() {
        Some(x) => Some(*x),
        None => None,
    }
}

pub fn first_raw(n: &N) -> Option<u32> {
    let mut it = D::raw_nodes(n);
    match it.next() {
        Some(x) => Some(*x),
        None => None,
    }
}
