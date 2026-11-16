//@ [!lean] skip
// An assertion over a concrete boolean (`debug_assert!(false)` gives
// `_4 = const false; assert(move _4 == true)`): the operand was evaluated (and
// moved) twice.

pub fn get_or_zero(x: Option<u32>) -> u32 {
    match x {
        Some(n) => n,
        None => {
            debug_assert!(false);
            0
        }
    }
}
