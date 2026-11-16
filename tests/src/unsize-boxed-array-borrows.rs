//@ [!lean] skip
// `vec![x]` with `x : &T` casts the output of `Box::new([x])` from
// `Box<[&T; 1]>` to `Box<[&T]>`. The target type of the cast has body regions:
// the symbolic value introduced for the output had a type with body regions
// ("ty_regions shouldn't be called on erased or body regions"). Patterns of
// openmls `StagedCommit::credentials_to_verify` and
// `TreeSyncDiff::encryption_keys`.
pub struct C(u32);

pub enum P {
    A(C),
    B(Vec<C>),
    N,
}

pub struct S {
    leaf: Option<C>,
    props: Vec<P>,
}

pub fn single(c: &C) -> Vec<&C> {
    vec![c]
}

pub fn join_after(s: &S) -> usize {
    let v = if let Some(c) = &s.leaf { vec![c] } else { vec![] };
    v.len()
}

impl S {
    pub fn creds(&self) -> impl Iterator<Item = &C> {
        let first = if let Some(c) = &self.leaf {
            vec![c]
        } else {
            vec![]
        };
        first
            .into_iter()
            .chain(self.props.iter().flat_map(|p: &P| match p {
                P::A(c) => vec![c].into_iter(),
                P::B(cs) => cs.iter().collect::<Vec<_>>().into_iter(),
                _ => vec![].into_iter(),
            }))
    }
}

pub struct D<'a> {
    v: &'a Vec<Option<C>>,
    idx: Vec<usize>,
}

impl<'a> D<'a> {
    pub fn keys(&self, x: usize) -> impl Iterator<Item = &C> {
        let first = if let Some(c) = &self.v[x] {
            vec![c]
        } else {
            vec![]
        };
        first
            .into_iter()
            .chain(self.idx.clone().into_iter().filter_map(move |i| {
                if let Some(c) = self.v[i].as_ref() {
                    if i != x { Some(c) } else { None }
                } else {
                    None
                }
            }))
    }
}
