//@ [!lean] skip
//@ [lean] known-failure
// At the exits of the loop, the slice iterator is under two different mutable
// loans; joining them would require regions for the shared borrows inside the
// iterator. Not supported yet: this used to be an internal error.

pub fn f(s: &[u32]) -> u32 {
    let mut acc = 1;
    for x in s.iter() {
        if *x == 0 {
            acc = *x
        } else {
            break;
        }
    }
    acc
}
