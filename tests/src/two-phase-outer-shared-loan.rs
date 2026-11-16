//@ [!lean] skip
// A two-phase borrow of a field (`&two-phase-mut self.s`) reserved while a
// value borrowed from the whole `self` through function calls (`r`) is still
// live: the reservation used to end the shared loan over `self` (write
// access), and `r` became bottom ("Can not apply a projection to the ⊥
// value").
pub struct Secret(Vec<u8>);
impl Clone for Secret { fn clone(&self) -> Self { Secret(self.0.clone()) } }
pub struct Ep { r: Secret }
impl Ep { pub fn rp(&self) -> &Secret { &self.r } }
pub struct St { v: Vec<Secret>, e: u32 }
impl St {
    pub fn add(&mut self, x: u32, y: Secret) { self.v.push(y); self.e = x }
}
pub struct Ctx { e: u32 }
impl Ctx { pub fn epoch(&self) -> u32 { self.e } }
pub struct G { ep: Ep, s: St, c: Ctx }
impl G {
    pub fn ctx(&self) -> &Ctx { &self.c }
    pub fn eps(&self) -> &Ep { &self.ep }
    pub fn f(&mut self) {
        let r = self.eps().rp();
        self.s.add(self.ctx().epoch(), r.clone());
    }
}
