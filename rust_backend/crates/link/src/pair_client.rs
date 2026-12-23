//! The phone's half of pairing for the app, which sends the requests itself
//! (`linkPairStart`, `linkPairConfirm`, `linkPairVerify`). The key and the
//! PIN never leave this module, and the app saves a computer only after
//! `verify` said its confirmation is right.

use crate::auth::hex;
use crate::pake::{Confirmations, Context, Method, Phone};
use crate::store::random_bytes;
use std::collections::VecDeque;
use std::sync::Mutex;

/// Exchanges the app left unfinished are forgotten oldest first.
const MAX_EXCHANGES: usize = 4;

enum Exchange {
    Started(Phone),
    Confirmed(Confirmations),
}

#[derive(Default)]
pub(crate) struct PairClient {
    exchanges: Mutex<VecDeque<(String, Exchange)>>,
}

impl PairClient {
    /// Starts an exchange: its ID and the message for `pair/start`. `None`
    /// for an unknown `method`.
    pub(crate) fn start(
        &self,
        method: &str,
        secret: &str,
        device_id: &str,
        server_id: &str,
        fingerprint: &str,
    ) -> Result<Option<(String, String)>, String> {
        let Some(method) = Method::from_name(method) else {
            return Ok(None);
        };
        let id = hex(&random_bytes::<16>()?);
        let context = Context {
            method,
            device_id: device_id.to_owned(),
            server_id: server_id.to_owned(),
            fingerprint: fingerprint.to_ascii_lowercase(),
        };
        let (phone, message) = Phone::start(context, secret);
        self.keep(&id, Exchange::Started(phone));
        Ok(Some((id, message)))
    }

    /// The confirmation for `pair/finish`, from the computer's `message`.
    /// `None` when the exchange is gone or the message is not one.
    pub(crate) fn confirm(&self, id: &str, message: &str) -> Option<String> {
        let Exchange::Started(phone) = self.take(id)? else {
            return None;
        };
        let confirmations = phone.finish(message)?;
        let confirm = confirmations.phone();
        self.keep(id, Exchange::Confirmed(confirmations));
        Some(confirm)
    }

    /// Whether `confirm` proves that the computer derived the same key.
    /// Answers once for each exchange.
    pub(crate) fn verify(&self, id: &str, confirm: &str) -> bool {
        matches!(
            self.take(id),
            Some(Exchange::Confirmed(confirmations)) if confirmations.is_computer(confirm)
        )
    }

    fn keep(&self, id: &str, exchange: Exchange) {
        let mut exchanges = self.exchanges.lock().expect("link exchanges");
        if exchanges.len() >= MAX_EXCHANGES {
            exchanges.pop_front();
        }
        exchanges.push_back((id.to_owned(), exchange));
    }

    fn take(&self, id: &str) -> Option<Exchange> {
        let mut exchanges = self.exchanges.lock().expect("link exchanges");
        let index = exchanges.iter().position(|(known, _)| known == id)?;
        exchanges.remove(index).map(|(_, exchange)| exchange)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pake;

    fn start(client: &PairClient, pin: &str) -> (String, String) {
        client
            .start("pin", pin, "phone", "server", "FP")
            .unwrap()
            .unwrap()
    }

    fn answer(message: &str) -> (String, Confirmations) {
        let context = Context {
            method: Method::Pin,
            device_id: "phone".to_owned(),
            server_id: "server".to_owned(),
            fingerprint: "fp".to_owned(),
        };
        pake::answer(&context, "123456", message).unwrap()
    }

    #[test]
    fn confirms_then_verifies_once() {
        let client = PairClient::default();
        let (id, message) = start(&client, "123456");
        let (reply, computer) = answer(&message);
        let confirm = client.confirm(&id, &reply).unwrap();
        assert!(computer.is_phone(&confirm));
        assert!(client.verify(&id, &computer.computer()));
        assert!(!client.verify(&id, &computer.computer()));
        assert!(client.exchanges.lock().unwrap().is_empty());
    }

    #[test]
    fn refuses_a_wrong_or_early_confirmation() {
        let client = PairClient::default();
        let (id, message) = start(&client, "123456");
        let (reply, computer) = answer(&message);
        client.confirm(&id, &reply).unwrap();
        // Its own confirmation sent back proves nothing.
        assert!(!client.verify(&id, &computer.phone()));
        assert!(!client.verify(&id, &computer.computer()));

        let (id, message) = start(&client, "123456");
        let (_, computer) = answer(&message);
        assert!(!client.verify(&id, &computer.computer()));

        let (id, _) = start(&client, "123456");
        assert!(client.confirm(&id, "AAAA").is_none());
        assert!(client.start("proof", "1", "p", "s", "f").unwrap().is_none());
    }

    #[test]
    fn forgets_the_oldest_unfinished_exchange() {
        let client = PairClient::default();
        let (first, message) = start(&client, "123456");
        let (reply, _) = answer(&message);
        for _ in 0..MAX_EXCHANGES {
            start(&client, "123456");
        }
        assert!(client.confirm(&first, &reply).is_none());
        assert_eq!(client.exchanges.lock().unwrap().len(), MAX_EXCHANGES);
    }
}
