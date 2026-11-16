//@ [!lean] skip
// Joining the contexts after a `match` on a shared value whose content contains
// borrows (`&NT<'a>`, `&(u32, NodeRef<'a>)`) requires destructuring a shared
// value containing borrows in a region abstraction, which is not supported
// (`InterpBorrows.destructure_abs`). The failure is now recoverable: we don't
// join and duplicate the code after the `match` instead.

pub struct L<'a> {
    x: &'a u32,
}

pub enum NT<'a> {
    Leaf(L<'a>),
    Parent(&'a u32),
}

// Join after the match (like the derived `tls_codec::Size` impl of an enum
// whose variants contain borrows)
pub fn len(n: &NT) -> u32 {
    let l = match n {
        NT::Leaf(l) => *l.x,
        NT::Parent(p) => **p,
    };
    l + 1
}

pub enum NodeRef<'a> {
    Leaf(&'a u8),
    Parent(&'a u8),
}

// The shared value comes from the output of `split_first`
pub fn has(res: &[(u32, NodeRef<'_>)], x: u8) -> bool {
    match res.split_first() {
        None => false,
        Some(((_, node), rest)) => {
            let found = match node {
                NodeRef::Leaf(l) => **l == x,
                NodeRef::Parent(p) => **p == x,
            };
            found || has(rest, x)
        }
    }
}
