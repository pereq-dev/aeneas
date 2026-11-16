//@ [!lean] skip
// After `set_leaves` ends the region of the iterator, the borrow projectors
// over the `Filter` adapter (consumed by `cloned`) in the abstractions of
// its other regions (the regions of the closure) have given back loans. The
// expansion of the unrelated shared reference returned by `deref` (`&right`)
// asserted that *all* the borrow projectors in the context had no given back
// loans ("Unreachable", InterpExpansion). Pattern of openmls
// `TreeSyncParentNode::compute_tree_hash`.
use std::collections::HashSet;

#[derive(Clone)]
pub struct Node {
    leaves: Vec<u32>,
}

impl Node {
    pub fn leaves(&self) -> &[u32] {
        &self.leaves
    }

    pub fn set_leaves(&mut self, l: Vec<u32>) {
        self.leaves = l
    }
}

pub fn hash(_n: Option<&Node>, _l: &[u8], _r: &[u8]) -> u8 {
    0
}

pub fn filter_then_hash(node: &Node, left: Vec<u8>, right: Vec<u8>, excl: &HashSet<&u32>) -> u8 {
    let mut new_node = node.clone();
    let c: Vec<u32> = new_node
        .leaves()
        .iter()
        .filter(|x| !excl.contains(x))
        .cloned()
        .collect();
    new_node.set_leaves(c);
    hash(Some(&new_node), &left, &right)
}
