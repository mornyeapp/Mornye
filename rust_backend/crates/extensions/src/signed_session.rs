//! Gateway signed sessions shared by scope, with isolated extension permissions.

mod catalog;
mod coordinator;
mod device;
mod exchange;
mod fetch;
mod migration;
mod pow;
mod power;
pub mod protocol;
mod store;
#[cfg(test)]
mod tests;

pub use coordinator::{SignedRegistry, SignedSessionClient};
pub use store::{RecordStore, RuntimeHints};
