Factory server root CA
======================

For builds that connect to the self-hosted factory server, copy the server's
root CA certificate (PEM) here as `factory_ca.pem` BEFORE `flutter build`:

    deploy/factory/export-ca.sh > mobile/assets/certs/factory_ca.pem

It is loaded at start-up by `lib/core/config/factory_trust.dart` so Dart
networking (Supabase auth/REST/storage/realtime) trusts the server.
The file is git-ignored on purpose: each installation has its own CA.
