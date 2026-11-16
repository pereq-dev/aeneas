//@ [!lean] skip
// Function items used as closures. Charon generates `FnOnce`/`FnMut`
// implementations for the function items: their types bind the late-bound
// regions of the functions (`for<'a> E::ty<'a>`), which used to be rejected.

#[derive(Clone, Copy)]
pub enum E {
    A,
    B(u16),
}

pub enum T {
    A,
    B,
}

impl E {
    pub fn ty(&self) -> T {
        match self {
            E::A => T::A,
            E::B(_) => T::B,
        }
    }
}

/// A method taking a reference, used as a closure.
pub fn map_ty(x: Option<&E>) -> Option<T> {
    x.map(E::ty)
}

/// A trait method used as a closure.
pub fn unwrap_or_default<U: Default>(x: Option<U>) -> U {
    x.unwrap_or_else(U::default)
}

pub struct W(u32);

impl From<&E> for W {
    fn from(e: &E) -> W {
        match e {
            E::A => W(0),
            E::B(x) => W(*x as u32),
        }
    }
}

/// A trait method with a region in its trait arguments used as a closure.
pub fn map_from(x: Option<&E>) -> Option<W> {
    x.map(W::from)
}
