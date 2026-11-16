//@ [!lean] skip
// `debug_assert!(false)` in a branch followed by a join: the assertion always
// fails, and used to produce a `Panic` result that the join rejected
// ("Internal error", `eval_switch_with_join`).

pub fn g(x: Option<u32>) -> u32 { match x { Some(v) => v, None => 0 } }
pub fn f(o: Option<u32>, b: bool) -> u32 {
    let r = if let Some(x) = o {
        Some(x)
    } else {
        debug_assert!(false);
        None
    };
    let y = g(r);
    if b { y } else { g(r) }
}
