//@ [!lean] skip
// Ending the shared loan of `v` ends the region of the slice `s`, which is
// given back by `id_mut` (through `&mut R`, `R = &[u8]`) in the same cascade:
// the given back symbolic value stays in `s` with an ended region, and the
// greedy expansion before the next statement failed ("Internal error",
// `expand_symbolic_value_borrow`).

pub fn id_mut<R>(_r: &mut R) -> u8 {
    0
}

pub fn drop_after_given_back(v: Vec<u8>) -> u8 {
    let mut s = v.as_slice();
    let r = id_mut(&mut s);
    drop(v);
    r
}

pub trait Read {
    fn read_one(&mut self) -> u8;
}

impl Read for &[u8] {
    fn read_one(&mut self) -> u8 {
        if self.is_empty() {
            0
        } else {
            let x = self[0];
            *self = &self[1..];
            x
        }
    }
}

pub fn deser<R: Read>(r: &mut R) -> Result<u8, u32> {
    Ok(r.read_one())
}

// The pattern of openmls `PrivateMessageIn::sender_data`.
pub fn read_then_drop(v: Vec<u8>) -> Result<u8, u32> {
    let mut s = v.as_slice();
    let r = deser(&mut s);
    drop(v);
    r
}
