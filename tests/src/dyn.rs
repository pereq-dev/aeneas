//@ [!lean] skip

trait Trait {
    fn get(&self) -> u32;
}

impl Trait for u32 {
    fn get(&self) -> u32 {
        *self
    }
}

impl Trait for bool {
    fn get(&self) -> u32 {
        *self as u32
    }
}

fn bool_to_trait(b: bool) -> impl Trait {
    b
}

fn mk_trait(b: bool) -> Box<dyn Trait> {
    if b {
        Box::new(b)
    } else {
        Box::new(0)
    }
}

trait Into<T> {
    fn into(self) -> T;
}

// Checking that nothing wrong happens when mixing type variable indices
fn mk_into<U, V, T: Into<V> + 'static, W: Into<V> + 'static>(
    b: bool,
    x: T,
    y: W,
) -> Box<dyn Into<V>> {
    if b {
        Box::new(x)
    } else {
        Box::new(y)
    }
}

trait Trivial {}

fn dyn_closure(_: impl Trivial) {
    let f = |x: u32| -> u32 { x };
}

// Upcast between `dyn` types which only differ in their lifetime bound (the
// vtable is unchanged): this is what `thiserror` generates for `#[source]` /
// `#[from]` fields in `Error::source`.
fn shorten_dyn_lifetime<'a>(x: &'a (dyn Trait + 'static)) -> &'a (dyn Trait + 'a) {
    x
}

fn dyn_some<'a>(x: &'a u32) -> Option<&'a (dyn Trait + 'a)> {
    let y: &'a (dyn Trait + 'static) = &0u32;
    let _ = x;
    Some(y as &'a (dyn Trait + 'a))
}
