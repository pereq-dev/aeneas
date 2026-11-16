//@ [!lean] skip
// A promoted constant in a closure: Charon gives it the region parameters of
// the closure but references it without region arguments.

#[derive(PartialEq, Clone, Copy)]
pub enum T {
    A,
    B,
}

pub struct E(T);

impl E {
    pub fn ty(&self) -> T {
        self.0
    }
}

pub fn any_b(v: &Vec<E>) -> bool {
    v.iter().any(|e| e.ty() == T::B)
}
