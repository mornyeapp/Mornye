"""Checks for the Android identity used in the README and release notes."""

import unittest
from pathlib import Path

import apk_signing


PACKAGE = "com.zarz.mornye"
# apksigner verify --verbose --print-certs on the official v5.5.1 APKs.
DIGEST = "b23dfbb115ef3a8e10028f72a1f891ef0038d6ee93e8f4d905da04cca99d7316"
REPORT = f"""Verifies
Number of signers: 1
V3.0 Signer: certificate SHA-256 digest: {DIGEST}
V3.0 Signer: public key SHA-256 digest: aded588a3670c4293bdd43c7a8aa645905fe640d21cb6445272699f1d14690e1
"""


class ApkSigningTest(unittest.TestCase):
    def test_release_signer(self):
        apk_signing.verify(PACKAGE, REPORT)
        apk_signing.verify(PACKAGE, REPORT.replace("V3.0 Signer:", "Signer #1"))

    def test_wrong_package(self):
        with self.assertRaisesRegex(ValueError, "package"):
            apk_signing.verify(PACKAGE + ".debug", REPORT)

    def test_missing_wrong_or_ambiguous_certificate(self):
        for report in (
            "",
            REPORT.replace("certificate", "public key"),
            REPORT.replace(DIGEST, "0" * 64),
            REPORT.replace(DIGEST, DIGEST[:-1]),
            REPORT.replace("V3.0 Signer:", "Source Stamp Signer:"),
            REPORT.replace("signers: 1", "signers: 2"),
            REPORT + "Number of signers: 2\n",
            REPORT + f"Signer #2 certificate SHA-256 digest: {'0' * 64}\n",
        ):
            with self.subTest(report=report), self.assertRaises(ValueError):
                apk_signing.verify(PACKAGE, report)

    def test_readme_matches_release_info(self):
        readme = Path(__file__).resolve().parents[1] / "README.md"
        info = apk_signing.verification_info()
        self.assertEqual(info, f"{PACKAGE}\n{bytes.fromhex(DIGEST).hex(':').upper()}")
        self.assertIn(f"```text\n{info}\n```", readme.read_text(encoding="utf-8"))
