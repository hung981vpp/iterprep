# Supabase database CA

`supabase-prod-ca-2021.crt` is a public trust anchor, not a credential.
Downloaded over verified HTTPS on 2026-12-08 from the certificate link in
[Supabase's official database-access documentation](https://supabase.com/docs/guides/integrations/build-a-supabase-oauth-integration/database-token-access-for-trusted-partners#step-4-connect):

`https://supabase-downloads.s3-ap-southeast-1.amazonaws.com/prod/ssl/prod-ca-2021.crt`

- Subject: `CN=Supabase Root 2021 CA,O=Supabase Inc,L=New Castle,ST=Delware,C=US`
- Expires: 2031-04-26 10:56:53 UTC
- SHA-256: `807025ad50d4ed219d2c9c7d299c004f824eb00cf7f65afef607d07b72e6cafa`

The Identity pool always uses `sslmode=verify-full` and this CA for certificate
and hostname validation. Update this file from the vendor's authenticated official
documentation when the CA rotates; never disable verification to bypass a failure.
