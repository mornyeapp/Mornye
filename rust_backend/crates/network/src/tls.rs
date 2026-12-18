use rustls::ClientConfig;
use rustls::pki_types::CertificateDer;
use rustls::pki_types::pem::PemObject;
use std::io;
use std::sync::Arc;

pub(crate) fn configuration(extra_roots: &[CertificateDer<'static>]) -> io::Result<ClientConfig> {
    // rustls deprecates ring for lacking post-quantum key exchange; still our provider.
    #[allow(deprecated)]
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let builder = ClientConfig::builder_with_provider(Arc::clone(&provider))
        .with_safe_default_protocol_versions()
        .map_err(io::Error::other)?;
    let supplemental = CertificateDer::pem_slice_iter(include_bytes!("roots.pem"))
        .collect::<Result<Vec<_>, _>>()
        .map_err(io::Error::other)?;

    #[cfg(any(windows, target_vendor = "apple"))]
    let builder = {
        // Windows can build a trusted chain using intermediates and roots
        // unavailable in a snapshot of the local root store. Use the OS for
        // both chain and hostname validation, retaining scoped extra roots.
        let mut supplemental = supplemental;
        supplemental.extend_from_slice(extra_roots);
        let verifier =
            rustls_platform_verifier::Verifier::new_with_extra_roots(supplemental, provider)
                .map_err(io::Error::other)?;
        builder
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(verifier))
    };
    #[cfg(not(any(windows, target_vendor = "apple")))]
    let builder = {
        let load = || {
            let mut roots = rustls::RootCertStore::empty();
            roots.add_parsable_certificates(rustls_native_certs::load_native_certs().certs);
            #[cfg(target_os = "android")]
            for directory in [
                "/system/etc/security/cacerts",
                "/data/misc/keychain/certs-added",
                "/apex/com.android.conscrypt/cacerts",
            ] {
                if let Ok(entries) = std::fs::read_dir(directory) {
                    for entry in entries.flatten() {
                        if let Ok(pem) = std::fs::read(entry.path()) {
                            roots.add_parsable_certificates(
                                CertificateDer::pem_slice_iter(&pem).flatten(),
                            );
                        }
                    }
                }
            }
            roots.add_parsable_certificates(supplemental);
            Arc::new(roots)
        };
        // Match Go's process-wide system CA snapshot on Android. Only immutable
        // trust anchors are shared; caller-supplied roots never enter this cache.
        #[cfg(target_os = "android")]
        let roots = {
            static ROOTS: std::sync::OnceLock<Arc<rustls::RootCertStore>> =
                std::sync::OnceLock::new();
            Arc::clone(ROOTS.get_or_init(load))
        };
        #[cfg(not(target_os = "android"))]
        let roots = load();
        let roots = if extra_roots.is_empty() {
            roots
        } else {
            let mut scoped = (*roots).clone();
            scoped.add_parsable_certificates(extra_roots.iter().cloned());
            Arc::new(scoped)
        };
        builder.with_root_certificates(roots)
    };
    let mut config = builder.with_no_client_auth();
    config.resumption = rustls::client::Resumption::in_memory_sessions(64);
    Ok(config)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rustls::pki_types::PrivatePkcs8KeyDer;
    use rustls::{ClientConnection, ServerConfig, ServerConnection};

    #[test]
    fn platform_trust_keeps_extra_roots_scoped_and_checks_the_hostname() {
        let cert = rcgen::generate_simple_self_signed(vec!["music.example.test".into()]).unwrap();
        let provider = Arc::clone(configuration(&[]).unwrap().crypto_provider());
        let server = ServerConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(
                vec![cert.cert.der().clone()],
                PrivatePkcs8KeyDer::from(cert.signing_key.serialize_der()).into(),
            )
            .unwrap();
        let server = Arc::new(server);
        let verify = |host: &'static str, roots: &[CertificateDer<'static>]| {
            let mut client = ClientConnection::new(
                Arc::new(configuration(roots).unwrap()),
                host.try_into().unwrap(),
            )
            .unwrap();
            let mut peer = ServerConnection::new(Arc::clone(&server)).unwrap();
            let mut request = Vec::new();
            client.write_tls(&mut request).unwrap();
            peer.read_tls(&mut request.as_slice()).unwrap();
            peer.process_new_packets().unwrap();
            let mut response = Vec::new();
            peer.write_tls(&mut response).unwrap();
            client.read_tls(&mut response.as_slice()).unwrap();
            client
                .process_new_packets()
                .map(|_| !client.is_handshaking())
        };
        let roots = std::slice::from_ref(cert.cert.der());
        assert!(verify("music.example.test", roots).unwrap());
        assert!(verify("other.example.test", roots).is_err());
        assert!(verify("music.example.test", &[]).is_err());
    }
}
