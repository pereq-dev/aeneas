//@ [!lean] skip
//! Calling `next` on an iterator, then looping over the rest of the iterator.
//! The region abstraction of the first call to `next` contains an ended shared
//! loan (its output was used then dropped) and remains in the context: matching
//! the fixed point of the loop with the context at the loop entry used to fail
//! with "Could not match the contexts" (ended loans were not supported by the
//! context matcher).

pub struct Leaf {
    pub x: Option<u32>,
}

pub fn first_then_rest(t: &Vec<Leaf>) -> Vec<Option<u32>> {
    let mut nodes = Vec::new();
    let mut leaves = t.iter();
    if let Some(leaf) = leaves.next() {
        nodes.push(leaf.x);
    } else {
        return vec![];
    }
    for leaf in leaves {
        nodes.push(leaf.x);
    }
    nodes
}

pub fn first_then_zip(leaves: &Vec<Leaf>, parents: &Vec<Leaf>, max: usize) -> Vec<Option<u32>> {
    let mut nodes = Vec::new();
    let mut leaves = leaves.iter().take(max + 1);
    match leaves.next() {
        Some(leaf) => nodes.push(leaf.x),
        None => return vec![],
    }
    let default_parent = Leaf { x: None };
    let parents = parents
        .iter()
        .take(max)
        .chain((0..2).map(|_| &default_parent));
    for (leaf, parent) in leaves.zip(parents) {
        nodes.push(parent.x);
        nodes.push(leaf.x);
    }
    nodes
}
