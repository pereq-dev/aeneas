//@ [!lean] skip
// Charon erases the regions of the associated types it lifts to type
// parameters: the signature of `nodes` is
// `fn nodes<'a>(&'a N) -> Flatten<Iter<'a, Option<u32>>, &'_ Option<u32>, &'_ u32, option::Iter<'_, u32>>`.
// When the signature has a single region parameter, we use it for the erased
// regions.

pub struct N(Vec<Option<u32>>);

impl N {
    pub fn nodes(&self) -> impl Iterator<Item = &u32> {
        self.0.iter().flatten()
    }
}
